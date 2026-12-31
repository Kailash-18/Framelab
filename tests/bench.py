"""Compare two worker pools. Snapshots come from the isolated test database."""

import concurrent.futures as cf
import json
import os
import platform
import sqlite3
import statistics
import sys
import threading
import time
import uuid
from contextlib import closing
from importlib.metadata import version
from pathlib import Path

import httpx
import jwt

from tests.lab import lab


def identities(env):
    return [
        jwt.encode(
            dict(sub=f"load-{i}", aud="studio", exp=int(time.time()) + 300),
            env["SIGNING_KEY"],
            algorithm="HS256",
        )
        for i in range(50)
    ]


def run(slots):
    with lab(slots) as (base, env, worker, spawn):
        tokens = identities(env)
        start = threading.Barrier(51, timeout=60)

        def create(token):
            with httpx.Client(base_url=base, trust_env=False, timeout=20) as client:
                start.wait()
                t = time.perf_counter()
                try:
                    r = client.post(
                        "/api/generate",
                        headers={
                            "Authorization": "Bearer " + token,
                            "Idempotency-Key": str(uuid.uuid4()),
                        },
                    )
                    return (
                        r.status_code,
                        (time.perf_counter() - t) * 1000,
                        r.json().get("id"),
                    )
                except httpx.HTTPError:
                    return 0, (time.perf_counter() - t) * 1000, None

        with cf.ThreadPoolExecutor(50) as pool:
            futures = [pool.submit(create, t) for t in tokens]
            start.wait()
            t = time.perf_counter()
            results = [f.result() for f in futures]
            duration = time.perf_counter() - t
        samples = []
        with closing(sqlite3.connect(env["DB"])) as db:
            for offset in [2, 32, 62]:
                time.sleep(max(0, t + offset - time.perf_counter()))
                states = dict(
                    db.execute("select state,count(*) from jobs group by state")
                )
                samples.append(
                    dict(
                        seconds=round(time.perf_counter() - t, 2),
                        queued=states.get("queued", 0),
                        running=states.get("running", 0),
                        done=states.get("done", 0),
                        failed=states.get("failed", 0),
                        charges=db.execute("select count(*) from charges").fetchone()[
                            0
                        ],
                    )
                )
        times = sorted(r[1] for r in results)
        accepted = sum(r[0] == 202 for r in results)
        return dict(
            slots=slots,
            accepted=accepted,
            unique=len({i for _, _, i in results if i}),
            errors=50 - accepted,
            burst_seconds=round(duration, 3),
            accepted_per_s=round(accepted / duration, 2),
            median_ms=round(statistics.median(times), 2),
            p95_ms=round(times[47], 2),
            max_ms=round(times[-1], 2),
            samples=samples,
        )


if __name__ == "__main__":
    out = Path("evidence")
    out.mkdir(exist_ok=True)
    report = dict(
        os=platform.platform(),
        cpu=platform.machine(),
        logical_cpus=os.cpu_count(),
        python=sys.version.split()[0],
        sqlite=sqlite3.sqlite_version,
        packages={k: version(k) for k in ["httpx", "uvicorn", "fastapi"]},
        runs=[],
    )
    for slots in (2, 8):
        result = run(slots)
        print(result, flush=True)
        report["runs"].append(result)
        (out / "burst.json").write_text(json.dumps(report, indent=2))
