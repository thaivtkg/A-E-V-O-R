import hashlib
import pytest


def test_interrupted_and_duplicate(env):
    c, s, p, params = env
    grant(s)
    spec = dict(**params, name="one", size=1)
    url = "uploads/" + c.post("uploads", json=spec).json()["id"]
    assert c.put(url + "?offset=0", content=b"x").is_success
    (p / "one").write_bytes(b"original")
    assert (
        c.post(
            url + "/complete", json={"sha256": hashlib.sha256(b"x").hexdigest()}
        ).status_code
        == 409
    )
    assert (p / "one").read_bytes() == b"original"
    assert not list(p.glob("*.part"))
    spec["name"] = "two"
    url = "uploads/" + c.post("uploads", json=spec).json()["id"]
    s.update({})
    assert c.put(url + "?offset=0", content=b"x").status_code == 404
    assert not (p / "two").exists()


def test_capacity_and_limits(env):
    c, s, p, params = env
    grant(s)
    spec = dict(**params, name="test", size=2**48)
    assert c.post("uploads", json=spec).status_code == 507
    s.volumes["usb"]["fs"] = "FAT32"
    assert c.post("uploads", json=spec).status_code == 413
    spec["size"] = 0
    s.paused = True
    assert c.post("uploads", json=spec).status_code == 403
    s.paused = False
    spec["path"] += "/../"
    assert c.post("uploads", json=spec).status_code == 400


def test_empty(env):
    c, s, p, params = env
    grant(s)
    url = (
        "uploads/"
        + c.post("uploads", json=dict(**params, name="empty", size=0)).json()["id"]
    )
    assert c.post(
        url + "/complete", json={"sha256": hashlib.sha256().hexdigest()}
    ).is_success
    assert (p / "empty").read_bytes() == b""


def grant(s):
    user = s.db.devices()[0]["id"]
    s.db.set(f"write:usb:{user}", "1")
    return user


def test_upload(env):
    c, s, p, params = env
    folder = dict(**params, name="Ảnh")
    assert not c.get("status").json()["drives"][0]["writable"]
    assert c.post("folders", json=folder).status_code == 403
    grant(s)
    assert c.get("drives").json()[0]["writable"]
    assert c.post("folders", json=folder).is_success
    assert c.post("folders", json=folder).status_code == 409
    data = b"abc" * 400000
    target = dict(
        drive="usb", path=params["path"] + "/Ảnh", name="đẹp.jpg", size=len(data)
    )
    r = c.post("uploads", json=target)
    assert r.is_success, r.text
    url = "uploads/" + r.json()["id"]
    assert c.put(url + "?offset=3", content=b"x").status_code == 409
    assert c.put(url + "?offset=0", content=data[:800000]).is_success
    assert c.get(url).json()["offset"] == 800000
    assert not c.get("files", params=dict(drive="usb", path=target["path"])).json()[
        "items"
    ]
    assert c.put(url + "?offset=800000", content=data[800000:]).is_success
    assert c.post(
        url + "/complete", json={"sha256": hashlib.sha256(data).hexdigest()}
    ).is_success
    assert c.post("uploads", json=target).status_code == 409
    assert (p / "Ảnh" / "đẹp.jpg").read_bytes() == data


@pytest.mark.parametrize(
    "name",
    ["../test", "a:b", "\\evil", "NUL", ".aevor-" + "a" * 32 + ".part", "a/b", "x."],
)
def test_bad_name(env, name):
    c, s, p, params = env
    grant(s)
    assert c.post("uploads", json=dict(**params, name=name, size=1)).status_code == 400


def test_abort(env):
    c, s, p, params = env
    owner = grant(s)

    def begin():
        return (
            "uploads/"
            + c.post("uploads", json=dict(**params, name="x", size=0)).json()["id"]
        )

    url = begin()
    assert c.post(url + "/complete", json={"sha256": "0" * 64}).status_code == 409
    assert not (p / "x").exists()
    assert c.delete(begin()).is_success
    assert not list(p.glob("*.part"))
    url = begin()
    token = c.post("pair", json=dict(code=s.db.issue(), name="second")).json()["token"]
    headers = {"Authorization": "Bearer " + token}
    assert not c.get("drives", headers=headers).json()[0]["writable"]
    assert c.get(url, headers=headers).status_code == 404
    s.db.set(f"write:usb:{owner}", "0")
    assert (
        c.post(
            url + "/complete", json={"sha256": hashlib.sha256().hexdigest()}
        ).status_code
        == 403
    )
    assert not (p / "x").exists()
