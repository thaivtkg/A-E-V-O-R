import sys
from pathlib import Path

if not getattr(sys, "frozen", False):
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import logging, os, threading, uvicorn, socket
from PySide6.QtWidgets import QApplication, QMessageBox
from PySide6.QtCore import QTimer, QLockFile
from database.store import Store
from security.tls import identity
from api.server import create
from core.state import State
from ui.window import Window
from discovery.service import publish, PORT
from network.monitor import monitor


def main():
    app = QApplication(sys.argv)
    app.setQuitOnLastWindowClosed(False)
    if "--private-firewall" in sys.argv and getattr(sys, "frozen", False):
        import subprocess, hashlib

        target = str(Path(sys.executable).resolve())
        netsh = str(Path(os.environ["SystemRoot"]) / "System32/netsh.exe")
        suffix = hashlib.sha256(target.lower().encode()).hexdigest()[:12]

        def rule(*args):
            return subprocess.run(
                [netsh, "advfirewall", "firewall", *args],
                creationflags=subprocess.CREATE_NO_WINDOW,
                capture_output=True,
            ).returncode

        for proto, port in (("TCP", 47431), ("UDP", 5353)):
            name = f"name=Aevor-LAN-{proto}-{suffix}"
            if (
                rule("show", "rule", name) != 0
                and rule(
                    "add",
                    "rule",
                    name,
                    "dir=in",
                    "action=allow",
                    "profile=private",
                    "remoteip=localsubnet",
                    f"program={target}",
                    f"protocol={proto}",
                    f"localport={port}",
                )
                != 0
            ):
                QMessageBox.warning(
                    None,
                    "Aevor",
                    "Không thể thêm quy tắc Firewall. / Firewall setup failed.",
                )
                return
        QMessageBox.information(
            None,
            "Aevor",
            "Đã kiểm tra quy tắc mạng riêng. / Private network rules checked.",
        )
        return
    smoke = "--smoke" in sys.argv
    root = Path(os.environ["LOCALAPPDATA"]) / ("AevorTest" if smoke else "Aevor")
    root.mkdir(exist_ok=True)
    lock = QLockFile(str(root / "agent.lock"))
    if not lock.tryLock(0):
        QMessageBox.information(None, "Aevor", "Aevor đã chạy trong khay hệ thống.")
        return
    logging.basicConfig(
        filename=root / "agent.log",
        format='{"level":"%(levelname)s","event":"%(message)s"}',
    )
    fp, tls = identity(root)
    s = State(Store(root / "agent.db"), fp)
    s.fp = fp
    wake = threading.Event()
    stop = threading.Event()
    window = Window(s, wake, str(Path(__file__).with_name("aevor.ico")))
    # WM_DEVICECHANGE needs a native top-level HWND even on a hidden tray launch.
    window.winId()
    if "--tray" not in sys.argv:
        window.show()
    if smoke:
        import tempfile
        import win32file
        from desktop.usb.files import listing

        # Exercise the Windows file APIs inside the frozen executable.
        with tempfile.TemporaryDirectory(dir=root) as temporary:
            folder = Path(temporary).resolve()
            (folder / "probe.txt").write_text("Aevor", encoding="utf-8")
            volume = win32file.GetVolumeNameForVolumeMountPoint(folder.anchor)
            path = folder.relative_to(folder.anchor).as_posix()
            if listing(volume, path, "", "name", 0, 10)["total"] != 1:
                sys.exit(3)
        for n in range(7):
            window.render(n)
        QTimer.singleShot(50, window.qr)
        QTimer.singleShot(
            650,
            lambda: (
                app.activeModalWidget().accept() if app.activeModalWidget() else None
            ),
        )
        probe = socket.socket()
        probe.bind(("127.0.0.1", 0))
        server = uvicorn.Server(
            uvicorn.Config(
                create(s),
                proxy_headers=False,
                access_log=False,
                log_config=None,
                ws="websockets-sansio",
                **tls,
            )
        )
        thread = threading.Thread(target=server.run, args=([probe],), daemon=True)
        thread.start()
        QTimer.singleShot(1800, app.quit)
    else:
        sock = socket.socket()
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
        try:
            sock.bind(("0.0.0.0", PORT))
        except OSError:
            QMessageBox.critical(window, "Aevor", f"Không thể mở TCP {PORT}")
            return
        config = uvicorn.Config(
            create(s),
            access_log=False,
            log_config=None,
            log_level="critical",
            limit_concurrency=32,
            timeout_graceful_shutdown=2,
            ws_max_size=2048,
            ws="websockets-sansio",
            proxy_headers=False,
            **tls,
        )
        server = uvicorn.Server(config)
        threads = [
            threading.Thread(target=fn, args=args, daemon=True)
            for fn, args in [
                (server.run, ([sock],)),
                (monitor, (s, wake, stop)),
                (publish, (s, stop)),
            ]
        ]
        for t in threads:
            t.start()
        guard = QTimer(window)

        def check_threads():
            if not all(t.is_alive() for t in threads):
                guard.stop()
                QMessageBox.critical(
                    window,
                    "Aevor",
                    "Dịch vụ đã dừng. Hãy khởi động lại Aevor.\nService stopped. Please restart Aevor.",
                )
                app.quit()

        guard.timeout.connect(check_threads)
        guard.start(5000)
    app.exec()
    window.tray.hide()
    stop.set()
    wake.set()
    server.should_exit = True
    if smoke:
        thread.join(4)
        if not server.started or thread.is_alive():
            sys.exit(2)
    else:
        for t in threads:
            t.join(3)


if __name__ == "__main__":
    main()
