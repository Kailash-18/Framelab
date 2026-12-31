"""Measure local controls on fresh synthetic data. No external targets accepted."""

import json
import os
import secrets
import tempfile
import uuid
from pathlib import Path
from collections import Counter
from fastapi.testclient import TestClient


def audit():
    for name in ("PGHOST", "FRAMELAB_PG_DSN"):
        os.environ.pop(name, None)
    for key in ("SIGNING_KEY", "LUNA_PASSWORD", "RIVER_PASSWORD", "OPS_PASSWORD"):
        os.environ[key] = secrets.token_hex(32)
    from app import api

    with tempfile.TemporaryDirectory() as tmp:
        os.environ["DB"] = str(Path(tmp) / "check.db")
        with TestClient(api.app) as c:

            def auth(name):
                return {
                    "Authorization": "Bearer "
                    + c.post(
                        "/api/login",
                        json=dict(
                            name=name, password=os.environ[name.upper() + "_PASSWORD"]
                        ),
                    ).json()["token"]
                }

            luna = auth("luna")
            river = auth("river")
            ops = auth("ops")
            result = {
                "scope": "Local SQLite through FastAPI TestClient; PostgreSQL, proxy and edge not exercised",
                "public_metrics": c.get("/metrics").status_code,
            }
            result["denied_ops"] = [
                c.get("/api/ops", headers=luna).status_code for _ in range(5)
            ]
            result["auth_alert"] = any(
                "Access denied" in a
                for a in c.get("/api/ops", headers=ops).json()["alerts"]
            )
            result["anonymous"] = c.get("/api/me").status_code
            jid = c.post(
                "/api/generate", headers={**luna, "Idempotency-Key": str(uuid.uuid4())}
            ).json()["id"]
            result["owner"] = c.get("/api/jobs/" + jid, headers=luna).status_code
            result["other"] = c.get("/api/jobs/" + jid, headers=river).status_code
            result["storage"] = {
                p: c.get(p).status_code
                for p in [
                    "/studio.db",
                    "/.env",
                    "/assets/config.json",
                    "/assets/api.py",
                    "/assets/app.js.map",
                    "/files/" + jid,
                ]
            }
            for p in [
                "/",
                "/assets/app.js",
                "/assets/style.css",
                "/assets/config.json",
            ]:
                body = c.get(p).text
                assert all(
                    os.environ[key] not in body
                    for key in [
                        "SIGNING_KEY",
                        "LUNA_PASSWORD",
                        "RIVER_PASSWORD",
                        "OPS_PASSWORD",
                    ]
                )
                assert "localhost" not in body and "127.0.0.1" not in body
            result["frontend"] = (
                "no runtime credentials or loopback URLs found in four resources"
            )
            result["api_burst"] = Counter(
                c.get("/api/examples", headers=luna).status_code for _ in range(15)
            )
            result["page_burst"] = Counter(c.get("/").status_code for _ in range(35))
            result["rate_alert"] = any(
                "Rate limit" in a
                for a in c.get("/api/ops", headers=ops).json()["alerts"]
            )
            return result


if __name__ == "__main__":
    report = audit()
    print(json.dumps(report))
    Path("evidence").mkdir(exist_ok=True)
    Path("evidence/security-after.json").write_text(json.dumps(report, indent=2))

