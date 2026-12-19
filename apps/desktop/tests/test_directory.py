from api import server


def test_completed_page_survives_unavailable_change_tracking(env, monkeypatch):
    client, state, folder, params = env
    (folder / "Tệp.txt").write_text("Aevor")

    def tracking_stat(*args):
        raise PermissionError("directory timestamp unavailable")

    monkeypatch.setattr(server, "checked", tracking_stat)
    page = client.get("files", params=params)
    assert page.status_code == 200
    assert "Tệp.txt" in {item["name"] for item in page.json()["items"]}
