import os, hashlib, struct, shutil, logging
import win32api, win32file, pywintypes


def is_usb(letter):
    h = win32file.CreateFile("\\\\.\\" + letter, 0, 7, None, 3, 0, None)
    try:
        data = win32file.DeviceIoControl(h, 0x2D1400, bytes(12), 1024)
        return len(data) >= 32 and struct.unpack_from("<I", data, 28)[0] == 7
    finally:
        h.Close()


def scan():
    out = {}
    for root in win32api.GetLogicalDriveStrings().strip("\0").split("\0"):
        if root[:2].upper() == os.environ[
            "SystemDrive"
        ].upper() or win32file.GetDriveType(root) not in (2, 3):
            continue
        try:
            if not is_usb(root[:2]):
                continue
            guid = win32file.GetVolumeNameForVolumeMountPoint(root)
            name, serial, _, _, fs = win32api.GetVolumeInformation(root)
            total, used, free = shutil.disk_usage(root)
            i = hashlib.sha256(f"{guid}:{serial}".encode()).hexdigest()[:32]
            out[i] = dict(
                id=i,
                name=name or root[:2],
                letter=root[:2],
                root=guid,
                fs=fs,
                total=total,
                used=used,
                free=free,
            )
        except (OSError, pywintypes.error):
            logging.warning("volume_unavailable")
    return out
