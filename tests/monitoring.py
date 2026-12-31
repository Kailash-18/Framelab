"""Exercise only the disposable CI Compose project."""
import json
import os
import subprocess
import time
from pathlib import Path

import httpx


def compose(*args):
    return subprocess.check_output(["docker", "compose", *args], text=True)


def wait_for(check, description, seconds=180):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if check():
            print(description, flush=True)
            return
        time.sleep(5)
    raise RuntimeError(description + " timed out")


def notified(status):
    lines = compose("logs", "--no-log-prefix", "alert-receiver")
    for line in lines.splitlines():
        if line.startswith("{"):
            event = json.loads(line)
            if event.get("name") == "WorkerOffline" and event["status"] == status:
                return True
    return False


def check(client):
    def value(expr):
        response = client.get("/api/datasources/proxy/uid/framelab/api/v1/query",
                              params={"query": expr})
        response.raise_for_status()
        result = response.json()["data"]["result"]
        return float(result[0]["value"][1]) if result else None

    dashboard = client.get("/api/dashboards/uid/framelab")
    dashboard.raise_for_status()
    assert len(dashboard.json()["dashboard"]["panels"]) >= 10
    wait_for(lambda: value("sum(up)") == 3 and value("studio_worker_up") == 1
             and (value("node_memory_MemTotal_bytes") or 0) > 0, "All targets ready")
    try:
        compose("stop", "worker")
        wait_for(lambda: notified("firing"), "WorkerOffline fired")
    finally:
        compose("start", "worker")
    wait_for(lambda: notified("resolved") and value("studio_worker_up") == 1,
             "WorkerOffline resolved")
    Path("artifacts/audit/monitoring.json").write_text(json.dumps({
        "targets": 3, "dashboard": "framelab", "WorkerOffline": ["firing", "resolved"]
    }))


if __name__ == "__main__":
    if os.getenv("GITHUB_ACTIONS") != "true" or not os.getenv("COMPOSE_PROJECT_NAME", "").startswith("ci-"):
        raise SystemExit("Worker interruption is restricted to the isolated CI stack.")
    password = Path("secrets/grafana_password").read_text().strip()
    with httpx.Client(base_url="http://127.0.0.1:3000", auth=("admin", password),
                      trust_env=False) as grafana:
        check(grafana)
