import win32file, pytest
from fastapi.testclient import TestClient
from core.state import State
from database.store import Store
from api.server import create
from security.tls import identity


@pytest.fixture
def env(tmp_path):
    fp, _ = identity(tmp_path)
    assert identity(tmp_path)[0] == fp
    state = State(Store(tmp_path / "test.db"), fp)
    root = win32file.GetVolumeNameForVolumeMountPoint(tmp_path.anchor)
    folder = str(tmp_path)[3:].replace("\\", "/")
    state.update({"usb": dict(id="usb", root=root)})
    with TestClient(
        create(state), client=("127.0.0.1", 5000), base_url="https://testclient/api/v1/"
    ) as c:
        assert c.get("files", params={"drive": "usb"}).status_code == 401
        data = dict(code=state.db.issue(), name="Mobile")
        token = c.post("pair", json=data).json()["token"]
        assert c.post("pair", json=data).status_code == 401
        c.headers["Authorization"] = "Bearer " + token
        assert c.get("files", params={"drive": "usb"}).status_code == 403
        state.db.set("usb", "1")
        yield c, state, tmp_path, dict(drive="usb", path=folder)
