"""Run only against an isolated Compose environment with a fresh demo account."""

from pathlib import Path
import time
import uuid
import httpx


def main():
    env = dict(
        line.split("=", 1)
        for line in Path(".env").read_text().splitlines()
        if "=" in line
    )
    with httpx.Client(
        base_url="http://127.0.0.1:8080", trust_env=False, timeout=8
    ) as client:
        assert client.get("/health").status_code == 200
        assert client.get("/metrics").status_code == 404
        assert client.get("/.env").status_code in (403, 404)
        assert client.get("/assets/config.json").json() == {"base": "/api"}
        assert client.get("/api/me").status_code == 401
        result = client.post(
            "/api/login", json=dict(name="luna", password=env["LUNA_PASSWORD"])
        )
        result.raise_for_status()
        client.headers["Authorization"] = "Bearer " + result.json()["token"]
        key = {"Idempotency-Key": str(uuid.uuid4())}
        created = client.post("/api/generate", headers=key)
        assert created.status_code == 202
        jid = created.json()["id"]
        assert client.post("/api/generate", headers=key).json()["id"] == jid
        for _ in range(25):
            if client.get("/api/jobs/" + jid).json()["state"] == "done":
                break
            time.sleep(2)
        else:
            raise TimeoutError("Worker failed to finish")
        assert client.get("/api/me").json() == {"available": 2, "charged": 1}


if __name__ == "__main__":
    main()

