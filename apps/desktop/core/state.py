from collections import deque, defaultdict
import threading, time, socket
from fastapi import HTTPException


_EVENT_LEVELS = {
    "transfer.failed": "error",
    "server.disconnected": "warning",
    "usb.disconnected": "warning",
}


class State:
    def __init__(self, store, fp):
        self.db = store
        self.health = dict(id=fp[:24], name=socket.gethostname(), v=1)
        self.volumes = {}
        self.paused = False
        self.lock = threading.RLock()
        self.history = deque(maxlen=200)
        self.serial = 0
        self.active = {}
        self.clients = 0
        self.slots = threading.BoundedSemaphore(4)
        self.errors = defaultdict(list)
        self.watched = {}
        self.addresses = []

    def event(self, kind, level=None, **data):
        with self.lock:
            self.serial += 1
            self.history.append(
                dict(
                    seq=self.serial,
                    type=kind,
                    level=level or _EVENT_LEVELS.get(kind, "info"),
                    time=time.strftime("%H:%M:%S"),
                    **data,
                )
            )

    def clear_history(self):
        with self.lock:
            self.history.clear()

    def update(self, volumes):
        with self.lock:
            old = self.volumes
            self.volumes = volumes
            for i in old.keys() - volumes.keys():
                prev = old[i]
                self.event(
                    "usb.disconnected",
                    drive=i,
                    name=prev.get("name"),
                    letter=prev.get("letter"),
                )
            for i, v in volumes.items():
                if i not in old:
                    self.event(
                        "usb.connected",
                        drive=i,
                        name=v.get("name"),
                        letter=v.get("letter"),
                    )
                else:
                    prev = old[i]
                    meta = ("name", "letter", "fs", "root")
                    if any(prev.get(k) != v.get(k) for k in meta):
                        self.event(
                            "usb.updated",
                            drive=i,
                            name=v.get("name"),
                            letter=v.get("letter"),
                        )

    def writable(self, drive, device):
        return bool(
            device
            and drive in self.volumes
            and not self.paused
            and self.db.get(drive) == "1"
            and self.db.get(f"write:{drive}:{device}") == "1"
            and any(d["id"] == device for d in self.db.devices())
        )

    def drives(self, device=None):
        return [
            dict(
                {k: v for k, v in d.items() if k != "root"},
                shared=not self.paused and self.db.get(i) == "1",
                writable=self.writable(i, device),
            )
            for i, d in self.volumes.items()
        ]

    def root(self, i):
        d = self.volumes.get(i)
        if not d:
            raise HTTPException(404, "USB_NOT_CONNECTED")
        if self.paused or self.db.get(i) != "1":
            raise HTTPException(403, "PERMISSION_DENIED")
        return d["root"]

    def authenticate(self, ip, t=None, code=None, name=None):
        with self.lock:
            now = time.monotonic()
            if len(self.errors) > 4096:
                self.errors.clear()
            failures = self.errors[ip] = [v for v in self.errors[ip] if now - v < 60]
            if len(failures) >= 8:
                raise HTTPException(429, "RATE_LIMIT")
            ok = self.db.pair(code, name) if code is not None else self.db.lookup(t)
            if not ok:
                failures.append(now)
                raise HTTPException(401, "AUTHENTICATION_REQUIRED")
            return ok
