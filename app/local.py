"""Local development launcher. Does not deploy or change cloud resources."""

import os
import subprocess
import sys
import time
from pathlib import Path

if __name__ == "__main__":
    if not Path(".env").exists():
        subprocess.run([sys.executable, "-m", "app.bootstrap"], check=True)
    for line in Path(".env").read_text().splitlines():
        if line and not line.startswith("#"):
            key, value = line.split("=", 1)
            os.environ.setdefault(key, value)
    os.environ.setdefault("SLOTS", "8")
    from app import core

    core.init()
    server = subprocess.Popen(
        [
            sys.executable,
            "-m",
            "uvicorn",
            "app.api:app",
            "--no-access-log",
            "--host",
            "127.0.0.1",
            "--port",
            "8000",
        ]
    )
    worker = subprocess.Popen([sys.executable, "-m", "app.worker"])
    try:
        while server.poll() is None and worker.poll() is None:
            time.sleep(1)
    except KeyboardInterrupt:
        pass
    finally:
        for child in (worker, server):
            if child.poll() is None:
                child.terminate()
            child.wait()
