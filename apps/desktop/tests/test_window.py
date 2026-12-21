from pathlib import Path
from threading import Event

from core.state import State
from database.store import Store
from PySide6.QtWidgets import QApplication, QLabel
from ui.tray import event_notice
from ui.window import Window


def test_write_grant_per_device(monkeypatch):
    from PySide6.QtWidgets import QCheckBox

    monkeypatch.setenv("QT_QPA_PLATFORM", "offscreen")
    app = QApplication.instance() or QApplication([])
    s = State(Store(":memory:"), "123")
    token = s.db.pair(s.db.issue(), "Android")
    uid = s.db.lookup(token)[0]
    s.update(
        {
            "usb": dict(
                id="usb",
                name="Test",
                letter="F:",
                fs="NTFS",
                used=0,
                total=100,
                free=100,
            )
        }
    )
    s.db.set("usb", "1")
    w = Window(s, Event(), str(Path(__file__).parents[1] / "aevor.ico"))
    try:
        w.render(0)
        app.processEvents()
        overview_box = next(
            b for b in w.scroll.widget().findChildren(QCheckBox) if uid[:8] in b.text()
        )
        assert not overview_box.isChecked()
        w.render(1)
        app.processEvents()
        box = next(
            b for b in w.scroll.widget().findChildren(QCheckBox) if uid[:8] in b.text()
        )
        assert not box.isChecked()
        box.click()
        assert s.writable("usb", uid)
        w.share("usb", True)
        w.share("usb", False)
        assert not s.writable("usb", uid)
    finally:
        w.timer.stop()
        w.hide()
        w.tray.hide()
        s.db.db.close()


def test_restoring_from_tray_displays_changes_while_hidden(monkeypatch):
    monkeypatch.setenv("QT_QPA_PLATFORM", "offscreen")
    app = QApplication.instance() or QApplication([])
    s = State(Store(":memory:"), "123")
    w = Window(s, Event(), str(Path(__file__).parents[1] / "aevor.ico"))
    try:
        s.addresses = ["192.168.50.17"]
        w.tick()
        w.restore()
        app.processEvents()
        assert any(
            "192.168.50.17" in label.text()
            for label in w.scroll.widget().findChildren(QLabel)
        )
    finally:
        w.timer.stop()
        w.hide()
        w.tray.hide()
        s.db.db.close()


def test_tray_menu_updates_sharing_and_translates_notifications(monkeypatch):
    monkeypatch.setenv("QT_QPA_PLATFORM", "offscreen")
    app = QApplication.instance() or QApplication([])
    s = State(Store(":memory:"), "123")
    w = Window(s, Event(), str(Path(__file__).parents[1] / "aevor.ico"))
    messages = []
    monkeypatch.setattr(w.tray, "showMessage", lambda *args: messages.append(args))
    try:
        assert "Đang chờ USB" in w.tray.toolTip()
        w.pause_action.trigger()
        assert w.pause_action.text() == "Tiếp tục chia sẻ"
        assert messages[-1][0] == "Đã tạm dừng chia sẻ"
        s.update({"test": {"id": "test", "name": "Sample"}})
        s.update({})
        w.tick()
        assert messages[-1][0] == "USB đã được rút"
        s.event("usb.disconnected", drive="test")
        w.tick()
        assert len(messages) == 2
        w.language(1)
        assert w.pause_action.text() == "Resume sharing"
        s.event("server.connected")
        w.tick()
        assert messages[-1][0] == "Phone connected"
        assert event_notice("transfer.failed")[2] is True
        assert event_notice("usb.updated") is None
    finally:
        w.timer.stop()
        w.tray.hide()
        w.deleteLater()
        app.processEvents()
        s.db.db.close()


def test_activity_log_levels_filter_and_clear(monkeypatch):
    from PySide6.QtWidgets import QPushButton

    monkeypatch.setenv("QT_QPA_PLATFORM", "offscreen")
    app = QApplication.instance() or QApplication([])
    s = State(Store(":memory:"), "123")
    w = Window(s, Event(), str(Path(__file__).parents[1] / "aevor.ico"))
    try:
        s.event("server.connected")
        s.event("server.disconnected")
        s.event("transfer.failed", file="clip.mp4", direction="upload")
        w.render(4)
        app.processEvents()
        labels = [lbl.text() for lbl in w.scroll.widget().findChildren(QLabel)]
        assert "ERROR" in labels
        assert "WARNING" in labels
        assert "INFO" in labels
        assert any("clip.mp4" in text for text in labels)
        w.set_log_filter("error")
        app.processEvents()
        err_labels = [lbl.text() for lbl in w.scroll.widget().findChildren(QLabel)]
        assert "ERROR" in err_labels
        assert "WARNING" not in err_labels
        clear_btn = next(
            b for b in w.scroll.widget().findChildren(QPushButton) if "Xóa" in b.text()
        )
        clear_btn.click()
        app.processEvents()
        assert len(s.history) == 0
    finally:
        w.timer.stop()
        w.tray.hide()
        w.deleteLater()
        app.processEvents()
        s.db.db.close()
