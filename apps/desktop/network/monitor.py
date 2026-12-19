import os, time, logging
from desktop.usb.volumes import scan
from desktop.usb.files import checked
from fastapi import HTTPException


def monitor(s, wake, stop):
    deadline = 0
    while not stop.is_set():
        if wake.is_set() or time.monotonic() >= deadline:
            wake.clear()
            try:
                s.update(scan())
            except Exception:
                s.update({})
                logging.error("scan_failed")
            deadline = time.monotonic() + 30
        with s.lock:
            paths = list(s.watched.items())
        for (i, path), (when, seen) in paths:
            try:
                if time.monotonic() - seen > 180 or not s.clients:
                    new = None
                else:
                    new = os.stat(checked(s.root(i), path)).st_mtime_ns
            except (OSError, HTTPException):
                new = None
            if new != when:
                with s.lock:
                    s.watched.pop((i, path), None)
                if s.clients:
                    s.event("files.changed", drive=i)
        wake.wait(2 if paths else max(0.1, deadline - time.monotonic()))
