"""Loopback-only temporary directory for the Android emulator camera test."""

import os, sys, socket, time, threading, tempfile, json
from pathlib import Path
import qrcode, win32file, uvicorn
from PIL import Image

base = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(base / "apps"), str(base / "apps/desktop")]
from database.store import Store
from core.state import State
from api.server import create
from security.tls import identity


def run():
    with tempfile.TemporaryDirectory() as tmp, socket.socket() as sock:
        p = Path(tmp).resolve()
        folder = p / "volume"
        folder.mkdir()
        data = ("Aevor · Kiểm tra ngoại tuyến\n" * 200).encode("utf8")
        (folder / "Tài liệu.txt").write_bytes(data)
        nested = folder / "Dữ liệu"
        nested.mkdir()
        (nested / "Bản thử.txt").write_bytes(data)
        (nested / "Range.bin").write_bytes(bytes(range(256)) * 131072)
        fp, tls = identity(p)
        db = Store(p / "state.db")
        state = State(db, fp)
        root = win32file.GetVolumeNameForVolumeMountPoint(p.anchor) + str(folder)[3:]
        volume = dict(
            root=root,
            id="test",
            name="Aevor QA",
            letter="QA",
            used=50000000,
            free=50000000,
            total=100000000,
            fs="NTFS",
        )
        state.update({"test": volume})
        db.set("test", "1")
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
        api = create(state)
        server = uvicorn.Server(
            uvicorn.Config(
                api,
                proxy_headers=False,
                access_log=False,
                ws="websockets-sansio",
                **tls,
            )
        )
        t = threading.Thread(target=server.run, args=([sock],), daemon=True)
        t.start()
        qa = Path(os.environ.get("AEVOR_TOOLS", tempfile.gettempdir())) / "aevor-qa"
        qa.mkdir(parents=True, exist_ok=True)
        print(f"QA directory: {qa}", flush=True)
        target = qa / "camera.png"
        signal = qa / "qa-command"
        signal.unlink(missing_ok=True)

        def qr():
            payload = dict(
                **state.health, ips=["10.0.2.2"], port=port, fp=fp, code=db.issue()
            )
            code = qrcode.make(
                json.dumps(payload, separators=(",", ":")), box_size=6
            ).convert("RGB")
            frame = Image.new("RGB", (1280, 960), "white")
            frame.paste(code, (365 - code.width // 2, (960 - code.height) // 2))
            frame.save(target)
            print("Camera ready", flush=True)

        qr()
        try:
            seq = 0
            for _ in range(3600):
                with state.lock:
                    events = [e for e in state.history if e["seq"] > seq]
                for event in events:
                    seq = event["seq"]
                    print(event["time"], event["type"], flush=True)
                if signal.exists():
                    action = signal.read_text().strip()
                    signal.unlink()
                    if action == "exit":
                        break
                    if action == "remove":
                        state.update({})
                    if action == "attach":
                        state.update({"test": volume})
                    if action == "grant":
                        for device in db.devices():
                            db.set("write:test:" + device["id"], "1")
                        state.event("usb.updated", drive="test")
                    if action == "verify":
                        import hashlib

                        for file in folder.rglob("*.bin"):
                            with file.open("rb") as stream:
                                print(
                                    file.stat().st_size,
                                    hashlib.file_digest(stream, "sha256").hexdigest(),
                                    flush=True,
                                )
                    if action == "qr":
                        qr()
                time.sleep(0.5)
        finally:
            target.unlink(missing_ok=True)
            server.should_exit = True
            t.join(5)
            db.db.close()


if __name__ == "__main__":
    run()
