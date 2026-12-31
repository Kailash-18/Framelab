"""Run the lab locally with an isolated database and an ephemeral loopback server."""

import contextlib
import os
import secrets
import socket
import subprocess
import sys
import tempfile
import time
import urllib.request
from pathlib import Path


@contextlib.contextmanager
def lab(slots=4):
    with tempfile.TemporaryDirectory() as tmp:
        with socket.socket() as sock:
            sock.bind(("127.0.0.1", 0))
            port = sock.getsockname()[1]
        base = f"http://127.0.0.1:{port}"
        env = dict(os.environ, DB=str(Path(tmp) / "lab.db"), SLOTS=str(slots))
        for key in ("SIGNING_KEY", "LUNA_PASSWORD", "RIVER_PASSWORD", "OPS_PASSWORD"):
            env[key] = secrets.token_hex(32)
        env.pop("FRAMELAB_PG_DSN", None)
        env.pop("PGHOST", None)
        children = []
        with open(Path(tmp) / "lab.log", "w") as log:

            def spawn(*args):
                children.append(
                    subprocess.Popen(
                        [sys.executable, *args], env=env, stdout=log, stderr=log
                    )
                )
                return children[-1]

            try:
                server = spawn(
                    "-m", "uvicorn", "app.api:app", "--port", str(port), "--no-access-log"
                )
                for _ in range(100):
                    if server.poll() is not None:
                        raise RuntimeError(Path(log.name).read_text()[-1200:])
                    try:
                        with urllib.request.urlopen(base + "/health", timeout=1):
                            break
                    except OSError:
                        time.sleep(0.1)
                else:
                    raise RuntimeError("Startup timed out")
                worker = spawn("-m", "app.worker")
                time.sleep(1)
                yield base, env, worker, spawn
            finally:
                for child in children:
                    if child.poll() is None:
                        child.terminate()
                    child.wait(timeout=10)
