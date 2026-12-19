from PySide6.QtWidgets import QSystemTrayIcon

_MESSAGES = {
    "server.connected": (
        "Điện thoại đã kết nối",
        "Phone connected",
        "Aevor đã mở kết nối với điện thoại.",
        "Aevor opened a connection to your phone.",
    ),
    "server.disconnected": (
        "Điện thoại đã ngắt kết nối",
        "Phone disconnected",
        "Kết nối với điện thoại đã đóng.",
        "The connection to your phone closed.",
    ),
    "usb.connected": (
        "Đã nhận USB",
        "USB detected",
        "Mở Aevor để xem ổ và kiểm tra quyền chia sẻ.",
        "Open Aevor to view the drive and check sharing access.",
    ),
    "usb.disconnected": (
        "USB đã được rút",
        "USB removed",
        "Điện thoại không còn truy cập được ổ này.",
        "Your phone can no longer access this drive.",
    ),
    "transfer.completed": (
        "Đã gửi xong tệp",
        "File sent",
        "Máy tính đã gửi xong dữ liệu được yêu cầu.",
        "The PC finished sending the requested data.",
    ),
    "transfer.failed": (
        "Truyền tệp bị gián đoạn",
        "Transfer interrupted",
        "Mở mục Truyền tải để kiểm tra trạng thái.",
        "Open Transfers to check the status.",
    ),
}


def notify(tray, translate, title, body, warning=False):
    icon = (
        QSystemTrayIcon.MessageIcon.Warning
        if warning
        else QSystemTrayIcon.MessageIcon.Information
    )
    tray.showMessage(translate(*title), translate(*body), icon, 4500)


def event_notice(kind):
    message = _MESSAGES.get(kind)
    if message:
        return message[:2], message[2:], kind == "transfer.failed"
    return None
