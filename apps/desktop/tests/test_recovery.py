import subprocess
import pytest
from fastapi import HTTPException
from desktop.usb.files import checked


def test_resume_replug(env):
    client, state, p, params = env
    (p / "file").write_bytes(b"abcdef")
    params["path"] += "/file"
    url = "files/download"
    r = client.get(url, params=params, headers={"Range": "bytes=0-2"})
    old = state.volumes
    state.update({})
    assert client.get(url, params=params).json()["detail"] == "USB_NOT_CONNECTED"
    state.update(old)
    b = client.get(
        url, params=params, headers={"Range": "bytes=3-", "If-Match": r.headers["ETag"]}
    )
    assert r.content + b.content == b"abcdef"
    state.paused = True
    assert client.get(url, params=params).status_code == 403


def test_expiry_limit(env):
    client, state, _, _ = env
    code = state.db.issue()
    state.db.until = 0
    state.errors.clear()
    for _ in range(8):
        assert client.post("pair", json=dict(code=code, name="test")).status_code == 401
    assert client.post("pair", json=dict(code=code, name="test")).status_code == 429


def test_junction(tmp_path):
    target = tmp_path / "other"
    target.mkdir()
    folder = tmp_path / "folder"
    folder.mkdir()
    alias = folder / "link"
    subprocess.run(["cmd", "/c", "mklink", "/J", alias, target], check=True)
    try:
        with pytest.raises(HTTPException):
            checked(str(folder), "link")
    finally:
        alias.rmdir()
