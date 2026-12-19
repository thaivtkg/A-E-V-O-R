import os, stat, msvcrt, hashlib, re
from pathlib import PureWindowsPath
import win32file
from fastapi import HTTPException
from contextlib import contextmanager


def fail(code, status=400):
    raise HTTPException(status, code)


def safe(p):
    return (
        p
        and p not in (".", "..")
        and not re.fullmatch(r"\.aevor-[0-9a-f]{32}\.part", p, re.IGNORECASE)
        and not p.endswith((" ", "."))
        and not any(c in p for c in '\\:\0*?"<>|/')
        and not PureWindowsPath(p).is_reserved()
    )


def checked(root, path):
    cur = root
    if path:
        if not all(map(safe, path.split("/"))):
            fail("INVALID_PATH")
        for p in path.split("/"):
            cur = os.path.join(cur, p)
            if os.lstat(cur).st_file_attributes & stat.FILE_ATTRIBUTE_REPARSE_POINT:
                fail("INVALID_PATH")
    return cur


@contextmanager
def opened(root, path, directory=False):
    target = checked(root, path)
    h = win32file.CreateFile(
        target, 0x80000000, 1 if not directory else 3, None, 3, 0x02200000, None
    )
    try:
        final = win32file.GetFinalPathNameByHandle(h, 1)
        if (
            final.rstrip("\\") != target.rstrip("\\")
            or win32file.GetFileInformationByHandle(h)[0] & 1024
        ):
            fail("INVALID_PATH")
        if directory:
            yield target
        else:
            with os.fdopen(
                msvcrt.open_osfhandle(h.Detach(), os.O_RDONLY | os.O_BINARY), "rb"
            ) as f:
                yield f
    finally:
        if h:
            h.Close()


def info(root, path):
    p = checked(root, path)
    s = os.stat(p, follow_symlinks=False)
    d = stat.S_ISDIR(s.st_mode)
    return dict(
        path=path,
        name=os.path.basename(p),
        dir=d,
        size=0 if d else s.st_size,
        modified=s.st_mtime_ns // 1000000,
    )


def listing(root, path, q, sort, offset, limit):
    items = []
    with opened(root, path, True) as folder, os.scandir(folder) as entries:
        for e in entries:
            if not safe(e.name) or q.casefold() not in e.name.casefold():
                continue
            try:
                s = e.stat(follow_symlinks=False)
                if s.st_file_attributes & (1024 | 4):
                    continue
                d = e.is_dir(follow_symlinks=False)
                items.append(
                    dict(
                        name=e.name,
                        dir=d,
                        path=(path + "/" if path else "") + e.name,
                        size=0 if d else s.st_size,
                        modified=s.st_mtime_ns // 1000000,
                    )
                )
            except OSError:
                continue
            if len(items) > 100000:
                fail("DIRECTORY_TOO_LARGE", 413)
    items.sort(
        key=lambda x: (
            not x["dir"],
            x["name"].casefold() if sort == "name" else -x[sort],
            x["name"],
        )
    )
    return dict(items=items[offset : offset + limit], total=len(items))


def tag(f):
    s = os.fstat(f.fileno())
    h = hashlib.sha256(
        f"{s.st_ino}:{s.st_size}:{s.st_mtime_ns}:{s.st_ctime_ns}".encode()
    )
    for pos in {0, max(0, s.st_size - 65536)}:
        f.seek(pos)
        h.update(f.read(65536))
    return '"' + h.hexdigest() + '"', s.st_size
