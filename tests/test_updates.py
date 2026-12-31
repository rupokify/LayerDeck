import httpx
from fastapi.testclient import TestClient

from layerdeck import __version__
from layerdeck.api import create_app
from layerdeck.config import Settings
from layerdeck.updates import UpdateChecker, is_newer, parse_version

from conftest import FakeMoonraker


def newer_than_us():
    major, minor, patch = (int(x) for x in __version__.split("."))
    return f"v{major}.{minor}.{patch + 1}"


def transport(tag=None, status=200, calls=None, offline=False):
    def handler(req: httpx.Request) -> httpx.Response:
        if calls is not None:
            calls.append(req)
        if offline:
            raise httpx.ConnectError("Name or service not known")
        if status != 200:
            return httpx.Response(status, json={"message": "nope"})
        return httpx.Response(200, json={"tag_name": tag or newer_than_us(), "html_url": "https://github.com/rupokify/LayerDeck/releases/tag/x",
                                         "published_at": "2026-12-28T10:00:00Z"})
    return httpx.MockTransport(handler)


def make(settings, db, tr=None):
    app = create_app(settings, db=db, mr_factory=FakeMoonraker, run_background=False, updates_transport=tr)
    return app, TestClient(app)


def test_version_comparison():
    assert parse_version("v2.3.10") == (2, 3, 10) and parse_version("2.4") == (2, 4)
    assert parse_version("v2.4.0-rc1") is None and parse_version("latest") is None
    assert is_newer("2.3.10", "2.3.9") and not is_newer("2.3.2", "2.3.2") and not is_newer("2.3.1", "2.3.2")
    assert not is_newer("nonsense", "2.3.2")


def test_it_is_on_by_default_and_reports_a_newer_version(settings, db):
    calls = []
    _, c = make(settings, db, transport(calls=calls))
    st = c.get("/api/updates").json()
    assert st["enabled"] is True and st["asked"] is False and st["latest"] is None and calls == []      # asking is the background job's business
    st = c.post("/api/updates/check").json()
    assert st["available"] and st["latest"] == newer_than_us().lstrip("v") and st["current"] == __version__
    assert st["released"] and st["wiki"].endswith("/wiki/Updating-LayerDeck")
    assert len(calls) == 1 and calls[0].url.host == "api.github.com"
    assert set(calls[0].headers) <= {"host", "user-agent", "accept", "accept-encoding", "connection"}    # no cookies, no tokens
    assert c.get("/api/updates").json()["available"] is True                                           # remembered


def test_turned_off_means_no_request_at_all(settings, db):
    calls = []
    _, c = make(settings, db, transport(calls=calls))
    st = c.put("/api/updates", json={"enabled": False}).json()
    assert st["enabled"] is False and st["asked"] is True and st["available"] is False
    assert c.post("/api/updates/check").json()["latest"] is None
    assert calls == []
    assert c.put("/api/updates", json={"enabled": True}).json()["enabled"] is True and len(calls) == 1   # and back on


def test_up_to_date_and_pre_releases_do_not_nag(settings, db):
    _, c = make(settings, db, transport(tag=f"v{__version__}"))
    assert c.post("/api/updates/check").json()["available"] is False
    _, c2 = make(settings, db, transport(tag="v9.9.9-rc1"))
    st = c2.post("/api/updates/check").json()
    assert st["error"] and "Unexpected" in st["error"] and st["available"] is False


def test_without_internet_it_stays_quiet_and_keeps_the_last_answer(settings, db):
    _, c = make(settings, db, transport())
    c.post("/api/updates/check")                                    # an answer while online
    _, off = make(settings, db, transport(offline=True))
    r = off.post("/api/updates/check")
    st = r.json()
    assert r.status_code == 200 and st["error"] == "Couldn't reach github.com"
    assert st["latest"] == newer_than_us().lstrip("v") and st["available"] is True                     # still shows what it knew
    _, fresh = make(Settings(data_dir=settings.data_dir, auth_enabled=False), type(db)(settings.data_dir / "other.sqlite3"), transport(offline=True))
    st2 = fresh.post("/api/updates/check").json()
    assert st2["latest"] is None and st2["available"] is False and st2["error"]                         # never knew: nothing to show


def test_failures_back_off(settings, db):
    chk = UpdateChecker(db, __version__, True, transport(offline=True))
    import asyncio
    assert chk.retry_delay() == 3600
    for _ in range(5):
        asyncio.run(chk.check())
    assert chk.failures == 5 and chk.retry_delay() == 6 * 3600                                          # capped at six hours
    chk.transport = transport()
    asyncio.run(chk.check())
    assert chk.failures == 0 and chk.retry_delay() == 3600


def test_a_failed_answer_from_github_is_not_a_crash(settings, db):
    _, c = make(settings, db, transport(status=403))
    st = c.post("/api/updates/check").json()
    assert st["error"] == "Couldn't reach github.com" and st["available"] is False


def test_the_one_time_notice_is_remembered(settings, db):
    _, c = make(settings, db, transport())
    assert c.put("/api/updates", json={"asked": True}).json()["asked"] is True
    assert c.get("/api/updates").json()["asked"] is True and c.get("/api/updates").json()["enabled"] is True
    assert c.put("/api/updates", json={"enabled": "yes"}).status_code == 400


def test_the_owner_can_remove_the_option(tmp_path, db):
    s = Settings(data_dir=tmp_path, auth_enabled=False, update_check_allowed=False)
    calls = []
    _, c = make(s, db, transport(calls=calls))
    st = c.get("/api/updates").json()
    assert st["allowed"] is False and st["enabled"] is False
    assert c.put("/api/updates", json={"enabled": True}).status_code == 403
    assert c.post("/api/updates/check").json()["latest"] is None
    assert calls == []
