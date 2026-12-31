import json
import os
from pathlib import Path

import pytest
import yaml

from monitoring.archive import host


@pytest.fixture
def machine(tmp_path, monkeypatch):
    for key, value in {
        "HOST_ID": "i-first", "HOST_IP": "10.42.10.7", "APP_SG": "sg-example",
        "LOGS_BUCKET": "example-logs", "METRICS_BUCKET": "example-metrics",
        "STORAGE_ROLE": "storage", "AWS_REGION": "ap-south-1",
    }.items():
        monkeypatch.setenv(key, value)
    monkeypatch.setattr(host, "SETTINGS", tmp_path)
    monkeypatch.setattr(host, "SESSION", tmp_path)
    return tmp_path


def test_archive_config_and_scale_in(machine, monkeypatch):
    hosts = [["i-first", "10.42.10.7"], ["i-second", "10.42.11.9"]]
    monkeypatch.setattr(host, "aws", lambda *args: hosts)
    host.configure(host.discover())
    assert json.loads((machine / "peers.json").read_text()) == [{"targets": ["10.42.11.9:10901"]}]
    prom = yaml.safe_load((machine / "prometheus.yml").read_text())
    assert prom["global"]["external_labels"]["host_id"] == "i-first"
    assert prom["rule_files"] == ["/config/rules.yml"]
    loki = yaml.safe_load((machine / "loki.yaml").read_text())
    assert loki["memberlist"]["join_members"] == ["10.42.11.9:7946"]
    assert loki["storage_config"]["aws"]["bucketnames"] == "example-logs"
    cfg = yaml.safe_load((machine / "bucket.yml").read_text())["config"]
    assert cfg["aws_sdk_auth"] and cfg["bucket"] == "example-metrics"
    hosts.pop()
    host.discover()
    assert json.loads((machine / "peers.json").read_text()) == []


def test_session_rotation(machine, monkeypatch):
    calls = []

    def assume(*args):
        calls.append(args)
        return {"Credentials": {"SessionToken": str(len(calls)),
                                "Expiration": "2030-01-01T01:00:00+00:00"}}

    monkeypatch.setattr(host, "aws", assume)
    monkeypatch.setattr(os, "chown", lambda *args: None, raising=False)
    host.rotate()
    host.rotate()
    path = machine / "current"
    assert len(calls) == 1 and json.loads(path.read_text())["Token"] == "1"
    # Simulate the next scheduled rotation without sleeping.
    monkeypatch.setattr(host.time, "time", lambda: path.stat().st_mtime + 1801)
    if os.name == "nt":
        path.chmod(0o600)
    host.rotate()
    assert json.loads(path.read_text())["Token"] == "2"
    if os.name == "nt":
        path.chmod(0o600)


def test_postgres_events_follow_job_id(monkeypatch, capsys):
    from app import core
    monkeypatch.setattr(core.pg_queue, "enabled", lambda: True)
    monkeypatch.setattr(core.pg_queue, "claim", lambda: ("job-test", 2))
    monkeypatch.setattr(core.pg_queue, "finish", lambda *args: 1)
    assert core.claim() == ("job-test", 2)
    assert core.finish("job-test", 2, True) == 1
    monkeypatch.setattr(core.pg_queue, "finish", lambda *args: 0)
    assert core.finish("job-test", 1, True) == 0
    events = [json.loads(line) for line in capsys.readouterr().out.splitlines()]
    assert [event["event"] for event in events] == ["claimed", "done", "stale"]
    assert all(event["job"] == "job-test" for event in events)


def test_grafana_check_rejects_empty_logs():
    import httpx
    from tests.fleet import check_grafana

    def response(request):
        empty = "loki" in request.url.path
        return httpx.Response(200, json={"data": {"result": [] if empty else [{}]}})

    with httpx.Client(base_url="http://example.test", transport=httpx.MockTransport(response)) as client:
        with pytest.raises(SystemExit, match="Empty result for logs"):
            check_grafana(client)


def test_fleet_queries():
    root = Path("monitoring/archive")
    dashboard = json.loads((root / "dashboards/fleet.json").read_text(encoding="utf8"))
    sources = yaml.safe_load((root / "datasources.yaml").read_text())
    endpoints = {d["uid"]: d["url"] for d in sources["datasources"]}
    assert endpoints["fleet"] == "http://query:10902"
    assert endpoints["logs"] == "http://archive:3100"
    assert {p["datasource"]["uid"] for p in dashboard["panels"]} == {"logs", "fleet"}
    assert any('{project="framelab"}' in p["targets"][0]["expr"] for p in dashboard["panels"])
