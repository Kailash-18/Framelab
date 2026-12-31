"""Each profile gets its own temporary server, tokens and empty database."""

import json
import os
import sqlite3
import subprocess
import tempfile
import time
import uuid
from contextlib import closing
from pathlib import Path

import jwt

from tests.lab import lab


def identities(env):
    expires = int(time.time()) + 300
    return [
        jwt.encode(
            dict(sub=f"load-{i}", aud="studio", exp=expires),
            env["SIGNING_KEY"],
            algorithm="HS256",
        )
        for i in range(50)
    ]


def profile(slots, folder):
    with lab(slots) as (base, env, worker, spawn):
        fixture = Path(folder) / "users.json"
        fixture.write_text(
            json.dumps([dict(token=t, key=str(uuid.uuid4())) for t in identities(env)])
        )
        dest = Path("artifacts")
        dest.mkdir(exist_ok=True)
        start = time.monotonic()
        run = subprocess.run(
            [
                "k6",
                "run",
                "--no-usage-report",
                "--summary-export",
                str(dest / f"k6-{slots}.json"),
                "tests/load.js",
            ],
            env=dict(os.environ, LAB_URL=base, FIXTURE=fixture.as_posix()),
        )
        run.check_returncode()
        samples = []
        with closing(sqlite3.connect(env["DB"])) as db:
            for delay in [0, 32, 62]:
                time.sleep(max(0, start + delay - time.monotonic()))
                states = dict(
                    db.execute("SELECT state,count(*) FROM jobs GROUP BY state")
                )
                samples.append(
                    dict(
                        seconds=round(time.monotonic() - start, 2),
                        states=states,
                        charges=db.execute("SELECT count(*) FROM charges").fetchone()[
                            0
                        ],
                    )
                )
        (dest / f"queue-{slots}.json").write_text(json.dumps(samples, indent=2))
        assert sum(states.values()) == 50 and not states.get("failed")
        assert samples[-1]["charges"] == states.get("done", 0)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        for count in (2, 8):
            profile(count, folder)

