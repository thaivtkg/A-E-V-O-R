import pytest, win32file
from desktop.usb.files import checked
from fastapi import HTTPException


def test_files(env):
    c, s, p, params = env
    file = p / "Dữ liệu.txt"
    file.write_bytes(b"hello world")
    r = c.get("files", params=params)
    assert r.json()["items"][0]["name"] == file.name, r.text
    params["path"] += "/" + file.name

    def get(**headers):
        return c.get("files/download", params=params, headers=headers)

    r = get(Range="bytes=2-5")
    assert r.status_code == 206, r.text
    assert r.content == b"llo "
    assert get(Range="bytes=-5").content == b"world"
    assert get(Range="bytes=11-").status_code == 416
    file.write_bytes(b"changed")
    assert get(**{"If-Match": r.headers["etag"]}).status_code == 412
    s.update({})
    assert get().status_code == 404
    s.db.revoke(s.db.devices()[0]["id"])
    assert get().status_code == 401


def test_large(env):
    c, s, p, params = env
    with (p / "large").open("wb") as f:
        win32file.DeviceIoControl(
            __import__("msvcrt").get_osfhandle(f.fileno()), 0x900C4, None, 0
        )
        f.seek(2**32 + 100)
        f.write(b"end")
    params["path"] += "/large"
    r = c.get(
        "files/download", params=params, headers={"Range": f"bytes={2**32 + 100}-"}
    )
    assert r.content == b"end", r.content[:100]


def test_events(env):
    c, s, p, params = env
    with c.websocket_connect("/api/v1/events", headers=dict(c.headers)) as ws:
        assert ws.receive_json()["type"] == "server.connected"
        s.update({})
        assert ws.receive_json()["type"] == "usb.disconnected"


@pytest.mark.parametrize(
    "path",
    ["../a", "a/../b", "C:/Windows", "//host", "a:b", "x\\y", ".. ", "NUL", "/a"],
)
def test_paths(path):
    with pytest.raises(HTTPException):
        checked("X:\\", path)
