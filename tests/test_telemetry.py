import json
import secrets
from pathlib import Path

import yaml
from fastapi.testclient import TestClient


def test_service_credentials(tmp_path, monkeypatch, capsys):
    for key in ("SIGNING_KEY", "LUNA_PASSWORD", "RIVER_PASSWORD", "OPS_PASSWORD"):
        monkeypatch.setenv(key, secrets.token_hex(32))
    monkeypatch.delenv("PGHOST", raising=False)
    monkeypatch.delenv("FRAMELAB_PG_DSN", raising=False)
    monkeypatch.setenv("DB", str(tmp_path / "test.db"))
    from app import api, core, telemetry
    core.init()
    monkeypatch.setattr(telemetry, "SECRET_DIR", tmp_path)
    token, webhook = secrets.token_hex(32), secrets.token_hex(32)
    reader = {"Authorization": "Bearer " + token}
    writer = {"Authorization": "Bearer " + webhook}
    client = TestClient(api.app)
    assert client.get("/metrics", headers=reader).status_code == 401
    (tmp_path / "metrics_token").write_text(token)
    (tmp_path / "alert_token").write_text(webhook)
    assert "studio_worker_up" in client.get("/metrics", headers=reader).text
    assert client.get("/api/ops", headers=reader).status_code == 401
    assert client.get("/metrics", headers=writer).status_code == 401
    receiver = TestClient(telemetry.receiver)
    assert receiver.post("/alerts", headers=reader).status_code == 401
    for status in ("firing", "resolved"):
        payload = {"alerts": [{"labels": {"alertname": "WorkerOffline"},
                               "annotations": {}, "status": status}]}
        assert receiver.post("/alerts", headers=writer, json=payload).status_code == 200
    logs = capsys.readouterr().out
    assert token not in logs and webhook not in logs
    assert "firing" in logs and "resolved" in logs


def test_provisioned_dashboard():
    root = Path("monitoring")
    dashboard = json.loads((root / "dashboards/framelab.json").read_text(encoding="utf8"))
    source = yaml.safe_load((root / "provisioning/datasources/prometheus.yaml").read_text())
    assert all(p["datasource"]["uid"] == source["datasources"][0]["uid"]
               for p in dashboard["panels"])
    rules = yaml.safe_load((root / "prometheus/rules.yml").read_text())
    names = {r["alert"] for r in rules["groups"][0]["rules"]}
    assert {"WorkerOffline", "InvalidApiTarget", "RepeatedDenials", "Throttling"} <= names
