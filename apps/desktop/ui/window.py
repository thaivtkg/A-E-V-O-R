import io
import json
import subprocess
import sys
import winreg
from ctypes.wintypes import MSG
from time import monotonic

import qrcode
from discovery.service import PORT
from PySide6.QtCore import QSize, Qt, QTimer
from PySide6.QtGui import QColor, QFont, QIcon, QPainter, QPixmap
from PySide6.QtWidgets import (
    QApplication,
    QButtonGroup,
    QCheckBox,
    QComboBox,
    QDialog,
    QFrame,
    QHBoxLayout,
    QLabel,
    QMenu,
    QProgressBar,
    QPushButton,
    QScrollArea,
    QSystemTrayIcon,
    QVBoxLayout,
    QWidget,
    QWidgetAction,
)
from ui.tray import event_notice, notify


def glyph(code, color):
    pix = QPixmap(48, 48)
    pix.fill(Qt.GlobalColor.transparent)
    paint = QPainter(pix)
    font = QFont("Segoe MDL2 Assets")
    font.setPixelSize(38)
    paint.setFont(font)
    paint.setPen(QColor(color))
    paint.drawText(pix.rect(), Qt.AlignmentFlag.AlignCenter, chr(code))
    paint.end()
    return QIcon(pix)


class Window(QWidget):
    def __init__(self, s, wake, icon):
        super().__init__()
        self.s = s
        self.wake = wake
        self.setWindowTitle("Aevor")
        self.setWindowIcon(QIcon(icon))
        self.resize(1020, 680)
        self.setMinimumSize(740, 550)
        self.tray = QSystemTrayIcon(self.windowIcon(), self)
        self.menu = QMenu(self)
        self.menu.setObjectName("trayMenu")
        self.menu.aboutToShow.connect(self.refresh_tray)
        self.tray.setContextMenu(self.menu)
        self.last_notice = {}
        self.tray.activated.connect(
            lambda reason: (
                self.restore()
                if reason == QSystemTrayIcon.ActivationReason.Trigger
                else None
            )
        )
        self.tray.show()
        self.page = 0
        self.seq = 0
        self.addr = []
        self.log_filter = "all"
        self.row = QHBoxLayout(self)
        self.row.setContentsMargins(0, 0, 0, 0)
        self.nav = QFrame()
        self.nav.setFixedWidth(238)
        self.row.addWidget(self.nav)
        self.left = QVBoxLayout(self.nav)
        self.left.setContentsMargins(14, 24, 14, 22)
        self.left.setSpacing(5)
        self.scroll = QScrollArea()
        self.scroll.setWidgetResizable(True)
        self.row.addWidget(self.scroll)
        self.setup()
        self.timer = QTimer(self)
        self.timer.timeout.connect(self.tick)
        self.timer.start(800)

    def restore(self):
        self.render(self.page)
        self.showNormal()
        self.raise_()
        self.activateWindow()

    def tr2(self, a, b):
        return b if self.en else a

    def setup(self):
        self.en = self.s.db.get("lang") == "en"
        t = self.tr2
        self.names = t(
            [
                "Tổng quan",
                "Thiết bị USB",
                "Thiết bị tin cậy",
                "Truyền tải",
                "Hoạt động",
                "Cài đặt",
                "Giới thiệu",
            ],
            [
                "Overview",
                "USB devices",
                "Trusted devices",
                "Transfers",
                "Activity",
                "Settings",
                "About",
            ],
        )
        theme = self.s.db.get("theme", "0")
        dark = (
            theme == "0"
            or theme == "2"
            and QApplication.styleHints().colorScheme() == Qt.ColorScheme.Dark
        )
        bg, panel, ink, border = (
            ("#0C0E14", "#151822", "#F1F3F8", "#292E3C")
            if dark
            else ("#F5F6FC", "#FFFFFF", "#181A2B", "#DDE0EA")
        )
        self.accent = "#A5B4FC" if dark else "#5557C4"
        muted = "#A7AFC4" if dark else "#58617D"
        selected = "#262B48" if dark else "#E8EAFF"
        self.setup_tray(panel, ink, border, muted, selected)
        self.setStyleSheet(f"""
 QWidget {{background:{bg};color:{ink};font: 10.5pt "Segoe UI";border:none}}
 QFrame#rail {{background:{panel};border-right:1px solid {border}}}
 QLabel {{background:transparent}}
 QFrame#section,QLabel#card,QComboBox {{background:{panel};border:1px solid {border};border-radius:15px}}
 QLabel#card,QComboBox {{padding:17px}}
 QLabel#title {{font:600 22pt "Segoe UI";}}
 QLabel#heading {{font:600 13pt "Segoe UI";}}
 QLabel#sub {{color:{muted};font-size:10pt}}
 QLabel#logo {{font:700 14pt "Segoe UI";letter-spacing:3px}}
 QPushButton {{padding:11px 14px;border-radius:10px;background:{panel};border:1px solid {border}}}
 QFrame#rail QPushButton {{text-align:left;background:transparent;color:{muted};border:none}}
 QPushButton:hover {{border-color:{self.accent}}}
 QFrame#rail QPushButton:hover,QFrame#rail QPushButton:checked {{background:{selected};color:{self.accent};font-weight:600}}
 QPushButton#primary {{background:#979AFC;color:#101220;border-color:#979AFC;font-weight:600}}
 QPushButton#primary:hover {{background:#A5B4FC}}
 QPushButton#chip {{padding:7px 12px;border-radius:9px;font-size:9.5pt}}
 QPushButton#chip:checked {{background:{selected};color:{self.accent};border-color:{self.accent};font-weight:600}}
 QLabel#log_time {{color:{muted};font-family:"Consolas","Segoe UI";font-size:9.5pt}}
 QLabel#log_error {{background:{'#3B1820' if dark else '#FEE2E2'};color:{'#FCA5A5' if dark else '#B91C1C'};border-radius:6px;padding:2px 8px;font-size:8.5pt;font-weight:700}}
 QLabel#log_warning {{background:{'#3A2A12' if dark else '#FEF3C7'};color:{'#FCD34D' if dark else '#B45309'};border-radius:6px;padding:2px 8px;font-size:8.5pt;font-weight:700}}
 QLabel#log_info {{background:{'#182942' if dark else '#DBEAFE'};color:{'#93C5FD' if dark else '#1D4ED8'};border-radius:6px;padding:2px 8px;font-size:8.5pt;font-weight:700}}
 QCheckBox {{background:transparent;spacing:10px;padding:6px 4px;font-weight:500}}
 QCheckBox::indicator {{width:20px;height:20px;border-radius:6px;border:2px solid {muted};background:{bg}}}
 QCheckBox::indicator:hover {{border-color:{self.accent}}}
 QCheckBox::indicator:checked {{background:#8B8DF8;border-color:#8B8DF8}}
 QProgressBar {{background:{border};border-radius:4px;max-height:8px}}
 QProgressBar::chunk {{background:#8B8DF8;border-radius:4px}}
 """)
        self.nav.setObjectName("rail")
        while self.left.count():
            w = self.left.takeAt(0).widget()
            if w:
                w.deleteLater()
        brand = QWidget()
        brand.setStyleSheet("background:transparent")
        bar = QHBoxLayout(brand)
        symbol = QLabel()
        symbol.setPixmap(self.windowIcon().pixmap(42, 42))
        bar.addWidget(symbol)
        logo = QLabel("AEVOR")
        logo.setObjectName("logo")
        bar.addSpacing(6)
        bar.addWidget(logo)
        bar.addStretch()
        self.left.addWidget(brand)
        self.left.addSpacing(24)
        if hasattr(self, "group"):
            self.group.deleteLater()
        self.buttons = []
        self.group = QButtonGroup(self)
        for index, name in enumerate(self.names):
            if index == 5:
                self.left.addStretch()
            b = QPushButton("   " + name)
            b.setIcon(
                glyph(
                    [0xE80F, 0xE88E, 0xE772, 0xE896, 0xE81C, 0xE713, 0xE946][index],
                    self.accent,
                )
            )
            b.setIconSize(QSize(21, 21))
            b.setCheckable(True)
            self.group.addButton(b, index)
            self.buttons.append(b)
            self.left.addWidget(b)
        self.group.idClicked.connect(self.render)
        self.left.addSpacing(14)
        footer = QLabel("    Seamless by nature.")
        footer.setObjectName("sub")
        self.left.addWidget(footer)
        self.render(self.page)

    def setup_tray(self, panel, ink, border, muted, selected):
        t = self.tr2
        self.menu.clear()
        self.menu.setStyleSheet(f"""
            QMenu#trayMenu {{
                background: {panel}; color: {ink}; border: 1px solid {border};
                border-radius: 10px; padding: 6px;
                font: 10pt "Segoe UI";
            }}
            QMenu#trayMenu::item {{
                padding: 8px 30px 8px 12px; margin: 1px 2px; border-radius: 6px;
            }}
            QMenu#trayMenu::item:selected {{ background: {selected}; color: {ink}; }}
            QMenu#trayMenu::icon {{ left: 10px; }}
            QMenu#trayMenu::separator {{
                height: 1px; margin: 5px 8px; background: {border};
            }}
        """)
        header = QWidget()
        header.setStyleSheet("background: transparent;")
        header.setAttribute(Qt.WidgetAttribute.WA_TransparentForMouseEvents)
        row = QHBoxLayout(header)
        row.setContentsMargins(12, 7, 12, 7)
        row.setSpacing(10)
        logo = QLabel()
        logo.setPixmap(self.windowIcon().pixmap(28, 28))
        row.addWidget(logo)
        labels = QVBoxLayout()
        labels.setSpacing(2)
        title = QLabel("Aevor")
        title.setStyleSheet(f'color: {ink}; font: 600 11pt "Segoe UI";')
        self.tray_status = QLabel()
        self.tray_status.setStyleSheet(f'color: {muted}; font: 9pt "Segoe UI";')
        labels.addWidget(title)
        labels.addWidget(self.tray_status)
        row.addLayout(labels, 1)
        heading = QWidgetAction(self.menu)
        heading.setDefaultWidget(header)
        self.menu.addAction(heading)
        self.menu.addSeparator()
        self.menu.addAction(
            glyph(0xE8A7, self.accent), t("Mở Aevor", "Open Aevor"), self.restore
        )
        self.pause_action = self.menu.addAction(
            glyph(0xE769, self.accent), "", self.pause
        )
        self.menu.addSeparator()
        self.menu.addAction(
            glyph(0xE8BB, muted), t("Thoát Aevor", "Quit Aevor"), QApplication.quit
        )
        self.refresh_tray()

    def refresh_tray(self):
        t = self.tr2
        if self.s.paused:
            status = t("Đã tạm dừng chia sẻ", "Sharing paused")
        else:
            shared = sum(drive["shared"] for drive in self.s.drives())
            if shared:
                status = t(
                    f"Đang chia sẻ {shared} ổ USB", f"Sharing {shared} USB drive(s)"
                )
            elif self.s.volumes:
                status = t("Chưa có ổ USB được chia sẻ", "No USB drives shared")
            else:
                status = t("Đang chờ USB", "Waiting for USB")
        self.tray_status.setText(status)
        self.tray.setToolTip(f"Aevor · {status}")
        self.pause_action.setText(
            t("Tiếp tục chia sẻ", "Resume sharing")
            if self.s.paused
            else t("Tạm dừng chia sẻ", "Pause sharing")
        )
        self.pause_action.setIcon(
            glyph(0xE768 if self.s.paused else 0xE769, self.accent)
        )

    def render(self, index):
        self.page = index
        self.buttons[index].setChecked(True)
        s = self.s
        t = self.tr2
        widget = QWidget()
        self.scroll.setWidget(widget)
        col = QVBoxLayout(widget)
        col.setContentsMargins(32, 32, 32, 32)
        col.setSpacing(12)

        def label(value, style="card"):
            l = QLabel(value)
            l.setTextFormat(Qt.TextFormat.PlainText)
            l.setWordWrap(True)
            l.setObjectName(style)
            col.addWidget(l)

        def action(name, fn, primary=False):
            b = QPushButton(name)
            if primary:
                b.setObjectName("primary")
            b.clicked.connect(fn)
            col.addWidget(b)

        def section():
            frame = QFrame()
            frame.setObjectName("section")
            layout = QVBoxLayout(frame)
            layout.setContentsMargins(22, 20, 22, 20)
            layout.setSpacing(12)
            col.addWidget(frame)
            return layout

        def line(parent, value, style="sub"):
            text = QLabel(value)
            text.setTextFormat(Qt.TextFormat.PlainText)
            text.setObjectName(style)
            text.setWordWrap(True)
            parent.addWidget(text)

        def meter(value, total):
            progress = QProgressBar()
            progress.setRange(0, 1000)
            progress.setValue(int(value * 1000 / max(1, total)))
            progress.setTextVisible(False)
            col.addWidget(progress)

        label(self.names[index], "title")
        col.addSpacing(6)
        if index == 0:
            host = section()
            line(host, s.health["name"], "heading")
            line(
                host,
                "    ·    ".join(f"{ip}:{PORT}" for ip in s.addresses)
                or t("Đang tìm mạng LAN", "Looking for LAN"),
            )
            line(
                host,
                (
                    "●   " + t("Đã tạm dừng", "Paused")
                    if s.paused
                    else "●   " + t("Theo quyền thiết bị", "Device permissions")
                )
                + "     ·     TLS     ·     "
                + str(s.clients)
                + t(" kết nối", " connected"),
            )
            row = QHBoxLayout()
            host.addLayout(row)
            link = QPushButton(t("  Ghép nối điện thoại", "  Pair phone"))
            link.setIcon(glyph(0xE109, "#101220"))
            link.setObjectName("primary")
            link.clicked.connect(self.qr)
            row.addWidget(link)
            pause = QPushButton(
                t("Tiếp tục chia sẻ", "Resume sharing")
                if s.paused
                else t("Tạm dừng chia sẻ", "Pause sharing")
            )
            pause.clicked.connect(self.pause)
            row.addWidget(pause)
            row.addStretch()
            col.addSpacing(10)
            label(
                t("Thiết bị USB", "USB devices") + "   ·   " + str(len(s.volumes)),
                "heading",
            )
        if index in (0, 1):
            if not s.volumes:
                empty = section()
                symbol = QLabel()
                symbol.setPixmap(glyph(0xE88E, self.accent).pixmap(36, 36))
                empty.addWidget(symbol)
                line(empty, t("Đang chờ USB", "Waiting for USB"), "heading")
                line(
                    empty,
                    t(
                        "Cắm USB vào máy tính, sau đó cho phép đọc ổ bạn muốn chia sẻ.",
                        "Connect a USB drive and grant read access to start sharing.",
                    ),
                )
            for d in s.drives():
                i = d["id"]
                label(
                    f"{d['name']}   {d['letter']}    ·    {d['fs']}\n{d['free'] / 2**30:.2f} / {d['total'] / 2**30:.2f} GiB "
                    + t("còn trống", "free")
                    + "    ·    "
                    + (
                        t("Đang chia sẻ", "Shared")
                        if d["shared"]
                        else t("Riêng tư", "Private")
                    )
                )
                meter(d["used"], d["total"])
                on = s.db.get(i) == "1"
                action(
                    t("Thu hồi quyền", "Revoke")
                    if on
                    else t("Cho phép đọc USB này", "Allow read access"),
                    lambda _, i=i, on=on: self.share(i, on),
                )
                if on:
                    perms = section()
                    line(
                        perms,
                        t(
                            "Quyền thêm tệp và thư mục từ điện thoại",
                            "Allow adding files and folders from phone",
                        ),
                        "heading",
                    )
                    devices = s.db.devices()
                    if not devices:
                        line(
                            perms,
                            t(
                                "Ghép nối điện thoại để cấp quyền thêm tệp và thư mục vào ổ USB này.",
                                "Pair a phone to grant permission to add files and folders to this USB drive.",
                            ),
                        )
                    for device in devices:
                        uid = device["id"]
                        box = QCheckBox(
                            t(
                                "Cho phép thêm tệp và thư mục",
                                "Allow new files and folders",
                            )
                            + " · "
                            + device["name"]
                            + " · "
                            + uid[:8]
                        )
                        box.setChecked(s.db.get(f"write:{i}:{uid}") == "1")
                        box.toggled.connect(
                            lambda value, drive=i, user=uid: self.write_access(
                                drive, user, value
                            )
                        )
                        perms.addWidget(box)
        if index == 2:
            if not s.db.devices():
                label(t("Chưa ghép nối", "No devices paired"))
            for device in s.db.devices():
                label(device["name"] + "    ·    " + device["id"][:8])
                action(t("Thu hồi", "Revoke"), lambda _, i=device["id"]: self.revoke(i))
        if index == 3:
            if not s.active:
                label(t("Không có tác vụ", "No active transfers"))
            for p, n, total in s.active.copy().values():
                label(f"{p}\n{n:,} / {total:,} B")
                meter(n, total)
        if index == 4:
            with s.lock:
                events = list(reversed(s.history))
            counts = {
                "all": len(events),
                "error": sum(1 for e in events if e.get("level") == "error"),
                "warning": sum(1 for e in events if e.get("level") == "warning"),
                "info": sum(1 for e in events if e.get("level", "info") == "info"),
            }
            bar = QHBoxLayout()
            bar.setSpacing(8)
            for key, vi_name, en_name in [
                ("all", "Tất cả", "All"),
                ("error", "Lỗi", "Error"),
                ("warning", "Cảnh báo", "Warning"),
                ("info", "Thông tin", "Info"),
            ]:
                btn = QPushButton(f"{t(vi_name, en_name)} ({counts[key]})")
                btn.setObjectName("chip")
                btn.setCheckable(True)
                btn.setChecked(self.log_filter == key)
                btn.clicked.connect(lambda _, k=key: self.set_log_filter(k))
                bar.addWidget(btn)
            bar.addStretch()
            clear_btn = QPushButton(t("Xóa nhật ký", "Clear"))
            clear_btn.setObjectName("chip")
            clear_btn.setEnabled(bool(events))
            clear_btn.clicked.connect(self.clear_logs)
            bar.addWidget(clear_btn)
            col.addLayout(bar)
            shown = [
                e
                for e in events
                if self.log_filter == "all" or e.get("level", "info") == self.log_filter
            ]
            box = section()
            if not shown:
                line(
                    box,
                    t("Chưa có hoạt động nào.", "No activity recorded."),
                    "sub",
                )
            for e in shown:
                level = e.get("level", "info")
                if level not in ("error", "warning", "info"):
                    level = "info"
                row = QHBoxLayout()
                row.setSpacing(10)
                ts = QLabel(e.get("time", ""))
                ts.setObjectName("log_time")
                ts.setFixedWidth(72)
                badge = QLabel(level.upper())
                badge.setObjectName(f"log_{level}")
                badge.setAlignment(Qt.AlignmentFlag.AlignCenter)
                badge.setFixedWidth(76)
                msg = QLabel(self.format_event(e))
                msg.setTextFormat(Qt.TextFormat.PlainText)
                msg.setWordWrap(True)
                row.addWidget(ts)
                row.addWidget(badge)
                row.addWidget(msg, 1)
                box.addLayout(row)
        if index == 5:
            for title, values, current, fn in [
                (
                    t("Ngôn ngữ", "Language"),
                    ["Tiếng Việt", "English"],
                    int(self.en),
                    self.language,
                ),
                (
                    t("Giao diện", "Theme"),
                    t(["Tối", "Sáng", "Hệ thống"], ["Dark", "Light", "System"]),
                    int(s.db.get("theme", "0")),
                    self.theme,
                ),
            ]:
                label(title, "sub")
                combo = QComboBox()
                combo.addItems(values)
                combo.setCurrentIndex(current)
                combo.activated.connect(fn)
                col.addWidget(combo)
            check = QCheckBox(t("Khởi động cùng Windows", "Start with Windows"))
            check.setChecked(s.db.get("run") == "1")
            check.clicked.connect(self.startup)
            col.addWidget(check)
            if getattr(sys, "frozen", False):
                col.addSpacing(12)
                action(
                    t(
                        "Cho phép Aevor qua Firewall · Mạng riêng",
                        "Allow Aevor through Firewall · Private network",
                    ),
                    self.firewall,
                )
        if index == 6:
            label(
                "Aevor   0.4.0\nSeamless by nature.\n\nHTTPS   ·   DNS-SD   ·   v1\nSHA-256\n"
                + s.fp
            )
        col.addStretch()

    def firewall(self):
        import ctypes

        from PySide6.QtWidgets import QMessageBox

        t = self.tr2
        if (
            QMessageBox.question(
                self,
                "Aevor",
                t(
                    "Cho phép Aevor nhận TCP 47431 và UDP 5353 từ cùng mạng con trên mạng Private? Windows sẽ hỏi quyền quản trị.",
                    "Allow TCP 47431 and UDP 5353 for this app on Private networks from the local subnet? Administrator approval is required.",
                ),
            )
            != QMessageBox.StandardButton.Yes
        ):
            return
        if (
            ctypes.windll.shell32.ShellExecuteW(
                None, "runas", sys.executable, "--private-firewall", None, 0
            )
            <= 32
        ):
            QMessageBox.warning(
                self,
                "Aevor",
                t("Chưa cấu hình được Firewall.", "Firewall setup did not start."),
            )

    def startup(self, on):
        args = (
            [sys.executable]
            + ([] if getattr(sys, "frozen", False) else [sys.argv[0]])
            + ["--tray"]
        )
        with winreg.CreateKey(
            winreg.HKEY_CURRENT_USER, r"Software\Microsoft\Windows\CurrentVersion\Run"
        ) as key:
            if on:
                winreg.SetValueEx(
                    key, "Aevor", 0, winreg.REG_SZ, subprocess.list2cmdline(args)
                )
            else:
                try:
                    winreg.DeleteValue(key, "Aevor")
                except FileNotFoundError:
                    pass
        self.s.db.set("run", str(int(on)))

    def theme(self, n):
        self.s.db.set("theme", str(n))
        self.setup()

    def language(self, n):
        self.s.db.set("lang", "en" if n else "vi")
        self.setup()

    def set_log_filter(self, level):
        self.log_filter = level
        self.render(4)

    def clear_logs(self):
        self.s.clear_history()
        self.render(4)

    def format_event(self, e):
        t = self.tr2
        kind = e.get("type", "")
        drive_name = e.get("name")
        letter = e.get("letter")
        if not drive_name and e.get("drive") in self.s.volumes:
            vol = self.s.volumes[e["drive"]]
            drive_name = vol.get("name")
            letter = vol.get("letter")
        drive_label = ""
        if drive_name and letter:
            drive_label = f" · {drive_name} ({letter})"
        elif drive_name:
            drive_label = f" · {drive_name}"
        elif letter:
            drive_label = f" · {letter}"
        file_name = e.get("file")
        file_label = f" · {file_name}" if file_name else ""
        direction = e.get("direction")

        if kind == "server.connected":
            return t("Điện thoại đã kết nối", "Phone connected")
        if kind == "server.disconnected":
            return t("Điện thoại đã ngắt kết nối", "Phone disconnected")
        if kind == "usb.connected":
            return t("Đã kết nối ổ USB", "USB drive connected") + drive_label
        if kind == "usb.disconnected":
            return t("Đã ngắt kết nối ổ USB", "USB drive disconnected") + drive_label
        if kind == "usb.updated":
            return (
                t("Cập nhật trạng thái hoặc quyền USB", "USB status or access updated")
                + drive_label
            )
        if kind == "files.changed":
            return (
                t("Nội dung trên USB có thay đổi", "Files changed on USB")
                + file_label
                + drive_label
            )
        if kind == "transfer.started":
            if direction == "upload":
                return (
                    t("Bắt đầu nhận tệp từ điện thoại", "Receiving file from phone")
                    + file_label
                )
            if direction == "download":
                return (
                    t("Bắt đầu gửi tệp tới điện thoại", "Sending file to phone")
                    + file_label
                )
            return t("Bắt đầu truyền tệp", "Transfer started") + file_label
        if kind == "transfer.completed":
            if direction == "upload":
                return (
                    t("Đã nhận xong tệp từ điện thoại", "Received file from phone")
                    + file_label
                )
            if direction == "download":
                return (
                    t("Đã gửi xong tệp tới điện thoại", "Sent file to phone")
                    + file_label
                )
            return t("Truyền tệp hoàn tất", "Transfer completed") + file_label
        if kind == "transfer.failed":
            if direction == "upload":
                return (
                    t(
                        "Nhận tệp từ điện thoại bị gián đoạn",
                        "Upload from phone interrupted",
                    )
                    + file_label
                )
            if direction == "download":
                return (
                    t(
                        "Gửi tệp tới điện thoại bị gián đoạn",
                        "Download to phone interrupted",
                    )
                    + file_label
                )
            return t("Truyền tệp bị gián đoạn", "Transfer interrupted") + file_label
        return kind

    def revoke(self, i):
        self.s.db.revoke(i)
        self.render(2)

    def write_access(self, drive, user, enabled):
        self.s.db.set(f"write:{drive}:{user}", "1" if enabled else "0")
        self.s.event("usb.updated", drive=drive)

    def share(self, i, on):
        self.s.db.set(i, "0" if on else "1")
        if on:
            for device in self.s.db.devices():
                self.s.db.set(f"write:{i}:{device['id']}", "0")
        self.s.event("usb.updated", drive=i)

    def pause(self):
        self.s.paused = not self.s.paused
        self.s.event("usb.updated")
        self.refresh_tray()
        if self.s.paused:
            notify(
                self.tray,
                self.tr2,
                ("Đã tạm dừng chia sẻ", "Sharing paused"),
                (
                    "Điện thoại tạm thời không thể đọc USB.",
                    "Your phone temporarily cannot read USB drives.",
                ),
            )
        else:
            notify(
                self.tray,
                self.tr2,
                ("Đã tiếp tục chia sẻ", "Sharing resumed"),
                (
                    "Các ổ USB đã cấp quyền có thể được truy cập lại.",
                    "Authorized USB drives are available again.",
                ),
            )

    def qr(self):
        s = self.s
        d = QDialog(self)
        d.setWindowTitle(self.tr2("Quét trong 120 giây", "Scan within 120 seconds"))
        box = QVBoxLayout(d)
        box.setContentsMargins(24, 24, 24, 24)
        title = QLabel(self.tr2("Ghép nối điện thoại", "Pair phone"))
        title.setObjectName("heading")
        box.addWidget(title)
        box.addWidget(
            QLabel(
                self.tr2(
                    "Mở Aevor trên điện thoại để quét mã.",
                    "Scan with Aevor on your phone.",
                )
            )
        )
        code = s.db.issue()
        data = dict(**s.health, ips=s.addresses[:5], port=PORT, fp=s.fp, code=code)
        buf = io.BytesIO()
        qrcode.make(json.dumps(data, separators=(",", ":")), box_size=5).save(
            buf, format="PNG"
        )
        pix = QPixmap()
        pix.loadFromData(buf.getvalue())
        l = QLabel()
        l.setPixmap(pix)
        box.addWidget(l)
        countdown = QLabel()
        countdown.setObjectName("sub")
        box.addWidget(countdown)
        remaining = QTimer(d)
        remaining.setSingleShot(True)
        remaining.start(120000)

        def update_time():
            countdown.setText(
                self.tr2("Mã dùng một lần   ·   ", "Single use   ·   ")
                + str(max(0, (remaining.remainingTime() + 999) // 1000))
                + " s"
            )

        update_time()
        tick = QTimer(d)
        tick.timeout.connect(update_time)
        tick.timeout.connect(lambda: d.accept() if s.db.code != code else None)
        tick.start(500)
        remaining.timeout.connect(d.reject)
        d.exec()
        tick.stop()
        s.db.code = None
        d.deleteLater()

    def tick(self):
        with self.s.lock:
            batch = [e for e in self.s.history if e["seq"] > self.seq]
        if batch:
            self.seq = batch[-1]["seq"]
            self.refresh_tray()
            now = monotonic()
            # Windows can replace a visible toast when several arrive together.
            for event in reversed(batch):
                kind = event["type"]
                notice = event_notice(kind)
                if notice and now - self.last_notice.get(kind, float("-inf")) >= 8:
                    self.last_notice[kind] = now
                    notify(self.tray, self.tr2, *notice)
                    break
        if self.isVisible() and (
            self.page == 3
            or batch
            and self.page < 5
            or self.page == 0
            and self.addr != self.s.addresses
        ):
            self.render(self.page)
        self.addr = self.s.addresses

    def nativeEvent(self, kind, message):
        msg = MSG.from_address(int(message))
        if msg.message == 0x219 and msg.wParam in (0x8000, 0x8004, 7):
            self.wake.set()
            QTimer.singleShot(1200, self.wake.set)
        return False, 0

    def changeEvent(self, e):
        super().changeEvent(e)
        if e.type() == e.Type.WindowStateChange and self.isMinimized():
            QTimer.singleShot(0, self.hide)

    def closeEvent(self, e):
        e.ignore()
        self.hide()
