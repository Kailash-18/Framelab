"""Kill an isolated lab worker mid-job. Advance only that job's lease for a fast test."""

import json
import sqlite3
import time
import uuid
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import httpx

from tests.lab import lab


def run():
    with (
        lab(1) as (base, env, worker, spawn),
        httpx.Client(base_url=base, trust_env=False) as client,
    ):

        def login(name):
            response = client.post(
                "/api/login",
                json={"name": name, "password": env[name.upper() + "_PASSWORD"]},
            )
            response.raise_for_status()
            return {"Authorization": "Bearer " + response.json()["token"]}

        owner = login("luna")
        other = login("river")
        key = str(uuid.uuid4())

        def submit(_):
            response = client.post(
                "/api/generate", headers={**owner, "Idempotency-Key": key}
            )
            assert response.status_code == 202
            return response.json()["id"]

        with ThreadPoolExecutor(8) as pool:
            ids = list(pool.map(submit, range(8)))
        assert len(set(ids)) == 1
        path = "/api/jobs/" + ids[0]

        def wait_for(state, attempt, timeout):
            deadline = time.monotonic() + timeout
            while time.monotonic() < deadline:
                job = client.get(path, headers=owner).json()
                if job.get("state") == state and job["attempt"] == attempt:
                    return
                time.sleep(1)
            raise TimeoutError(state)

        def account():
            return client.get("/api/me", headers=owner).json()

        wait_for("running", 1, 10)
        denied = client.get(path, headers=other).status_code
        assert denied == 404
        # Start the standby while the original worker still owns the lease.
        standby = spawn("-m", "app.worker")
        time.sleep(2)
        assert standby.poll() is None and worker.poll() is None
        worker.kill()
        worker.wait(timeout=5)
        held = account()
        assert held == {"available": 2, "charged": 0}
        conn = sqlite3.connect(env["DB"])
        with conn:
            conn.execute("UPDATE jobs SET lease=0 WHERE id=?", (ids[0],))
        conn.close()
        wait_for("running", 2, 10)
        wait_for("done", 2, 45)
        assert submit(9) == ids[0]
        final = account()
        assert final == {"available": 2, "charged": 1}
        return dict(
            backend="SQLite isolated lab; PostgreSQL/RDS not exercised",
            concurrent_requests=len(ids),
            unique_jobs=len(set(ids)),
            foreign_status=denied,
            worker_killed=True,
            standby_started_before_crash=True,
            lease="advanced manually in isolated fixture",
            attempts=2,
            after_crash=held,
            after_completion_and_replay=final,
        )


if __name__ == "__main__":
    result = run()
    print(result)
    Path("artifacts").mkdir(exist_ok=True)
    Path("artifacts/recovery.json").write_text(json.dumps(result, indent=2))
