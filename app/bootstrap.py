"""Create missing demo secrets without replacing existing values."""
import os
from pathlib import Path
from secrets import token_hex

def ensure_credentials():
    path = Path(".env")
    if path.is_symlink():
        raise RuntimeError("Run from the directory containing the actual .env")
    with os.fdopen(os.open(path, os.O_RDWR | os.O_CREAT | os.O_APPEND, 0o600), "a+") as f:
        f.seek(0)
        existing = f.read()
        keys = {line.partition("=")[0].strip() for line in existing.splitlines()}
        names = ("SIGNING_KEY", "LUNA_PASSWORD", "RIVER_PASSWORD", "OPS_PASSWORD")
        missing = [name for name in names if name not in keys]
        if missing and existing and not existing.endswith("\n"):
            f.write("\n")
        for name in missing:
            print(name + "=" + token_hex(32), file=f)

if __name__ == "__main__":
    ensure_credentials()
    if not os.getenv("PGHOST"):
        folder = Path("secrets")
        if folder.is_symlink():
            raise RuntimeError("Expected a local secrets directory")
        folder.mkdir(mode=0o700, exist_ok=True)
        if os.name == "posix":
            folder.chmod(0o700)
        for name in ("admin_password", "api_password", "worker_password",
                     "metrics_token", "alert_token", "grafana_password"):
            secret = folder / name
            if not secret.exists():
                with secret.open("x") as output:
                    output.write(token_hex(32))
            if os.name == "posix":
                secret.chmod(0o444)
