import secrets
import sqlite3
import time
from concurrent.futures import ThreadPoolExecutor

import pytest
from app import core


@pytest.fixture(autouse=True)
def isolated(tmp_path, monkeypatch):
    monkeypatch.delenv("PGHOST", raising=False)
    monkeypatch.delenv("FRAMELAB_PG_DSN", raising=False)
    monkeypatch.setenv("DB", str(tmp_path / "sample.db"))
    for key in ("SIGNING_KEY", "LUNA_PASSWORD", "RIVER_PASSWORD", "OPS_PASSWORD"):
        monkeypatch.setenv(key, secrets.token_hex(32))
    core.init()


def test_concurrent_hold():
    with ThreadPoolExecutor(8) as pool:
        ids = list(pool.map(lambda _: core.enqueue("a", "one"), range(8)))
    assert len(set(ids)) == 1
    with core.db() as c:
        assert core.balance(c, "a") == 2


def test_limit():
    with ThreadPoolExecutor(6) as pool:
        ids = list(pool.map(lambda i: core.enqueue("a", str(i)), range(6)))
    assert sum(bool(i) for i in ids) == 3


def test_stale_worker():
    jid = core.enqueue("a", "one")
    old = core.claim()
    with core.db(True) as c:
        c.execute("UPDATE jobs SET lease=0")
    new = core.claim()
    assert new == (jid, 2)
    assert not core.finish(*old, True)
    assert core.finish(*new, True)
    assert not core.finish(*new, True)
    with core.db() as c:
        assert c.execute("SELECT count(*) FROM charges").fetchone()[0] == 1


def test_released_holds():
    jid = core.enqueue("a", "bad")
    for _ in range(3):
        core.finish(*core.claim(), False)
    assert core.read_job("a", jid)["state"] == "failed"
    core.enqueue("a", "abandoned")
    with core.db(True) as c:
        core.reap(c, time.time() + 901)
        assert core.balance(c, "a") == 3


def test_scope():
    jid = core.enqueue("a", "test")
    assert core.read_job("b", jid) is None
    with core.db() as c:
        c.set_authorizer(core.read_policy)
        for sql in (
            "SELECT * FROM jobs",
            "SELECT * FROM charges",
            "UPDATE jobs SET state='done'",
        ):
            with pytest.raises(sqlite3.DatabaseError):
                c.execute(sql)


def test_config_guard(tmp_path, monkeypatch):
    from app import api, monitor

    assert api.target_ok()
    monkeypatch.setattr(api, "web", tmp_path)
    (tmp_path / "config.json").write_text('{"base":"http://localhost:8000/api"}')
    assert not api.target_ok()
    assert any("API target" in a for a in monitor.overview(api.target_ok())["alerts"])


def test_access(monkeypatch):
    from app import api, access, monitor
    from tests import security

    monkeypatch.setattr(api, "limits", access.Window())
    monkeypatch.setattr(monitor, "history", monitor.deque(maxlen=10000))
    report = security.audit()
    assert report["public_metrics"] == 401
    assert report["denied_ops"] == [403] * 5 and report["auth_alert"]
    assert (
        report["anonymous"] == 401 and report["other"] == 404 and report["owner"] == 200
    )
    assert report["api_burst"][429] >= 10 and report["page_burst"][429] >= 5
    assert report["rate_alert"]
    for path, status in report["storage"].items():
        assert status == (200 if path == "/assets/config.json" else 404)
