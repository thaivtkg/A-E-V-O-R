"""Real TLS, WSS, pinned Dart client against a loopback-only test server."""

import json, socket, threading, time, subprocess, sys, shutil, tempfile
from pathlib import Path
import win32file, uvicorn

root = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(root / "apps"), str(root / "apps/desktop")]
from security.tls import identity
from database.store import Store
from core.state import State
from api.server import create


class TestStore(Store):
    def pair(self, code, name):
        token = super().pair(code, name)
        if token:
            self.set("write:test:" + self.lookup(token)[0], "1")
        return token


with tempfile.TemporaryDirectory() as tmp:
    p = Path(tmp).resolve()
    fp, tls = identity(p)
    db = TestStore(p / "state.db")
    p = p / "volume"
    p.mkdir()
    state = State(db, fp)
    guid = win32file.GetVolumeNameForVolumeMountPoint(p.anchor)
    state.update({"test": dict(id="test", root=guid + str(p)[3:])})
    db.set("test", "1")
    (p / "Tiếng Việt.txt").write_bytes(b"0123456789")
    large = "--large" in sys.argv
    upload_large = "--upload-large" in sys.argv
    blocks = 1152
    if large:
        import hashlib, msvcrt

        assert shutil.disk_usage(p).free > 6 * 2**30
        with (p / "large.bin").open("wb") as f:
            win32file.DeviceIoControl(
                msvcrt.get_osfhandle(f.fileno()), 0x900C4, None, 0
            )
            f.seek(2**32 + 77)
            f.write(b"Aevor")
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
        config = uvicorn.Config(
            create(state),
            ws="websockets-sansio",
            proxy_headers=False,
            access_log=False,
            **tls,
        )
        server = uvicorn.Server(config)
        t = threading.Thread(target=server.run, args=([sock],), daemon=True)
        t.start()
        try:
            for _ in range(100):
                if server.started:
                    break
                time.sleep(0.05)
            assert server.started
            qr = dict(
                **state.health,
                code=db.issue(),
                fp=fp,
                port=port,
                ips=["127.0.0.1"],
                folder="",
                large=large,
                uploadLarge=upload_large,
                blocks=blocks,
            )
            dart = shutil.which("dart")
            if not dart:
                raise RuntimeError(
                    "Add flutter/bin to PATH before running integration tests"
                )
            subprocess.run(
                [
                    dart,
                    "run",
                    "tool/live.dart",
                    str(p / "received.bin"),
                ],
                cwd=root / "apps/android",
                input=json.dumps(qr) + "\n",
                text=True,
                check=True,
                timeout=900 if upload_large else 360,
            )
            assert (p / "Gửi" / "dữ liệu.bin").read_bytes() == bytes(range(256)) * 8193
            if upload_large:
                import hashlib
                expected = hashlib.sha256()
                block = bytes(range(256)) * 4096
                for i in range(blocks):
                    expected.update(i.to_bytes(4, "big") + block[4:])
                expected.update(bytes(range(256)))
                with (p / "Gửi" / "large-upload.bin").open("rb") as uploaded:
                    assert hashlib.file_digest(uploaded, "sha256").digest() == expected.digest()
                print("PASS 1152 MiB + 256 bytes upload SHA256")
            if large:
                with (
                    (p / "large.bin").open("rb") as a,
                    (p / "received.bin").open("rb") as b,
                ):
                    assert (
                        hashlib.file_digest(a, "sha256").digest()
                        == hashlib.file_digest(b, "sha256").digest()
                    )
                    print("PASS 4 GiB + 82 bytes SHA256")
        finally:
            server.should_exit = True
            t.join(6)
            db.db.close()
