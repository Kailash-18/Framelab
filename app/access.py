import os
import secrets
import time
from collections import defaultdict, deque
from threading import Lock

import jwt
from fastapi import HTTPException, Request


KEY = os.environ["SIGNING_KEY"]
if (
    len(KEY) < 32
    or min(
        len(os.environ[k]) for k in ("LUNA_PASSWORD", "RIVER_PASSWORD", "OPS_PASSWORD")
    )
    < 16
):
    raise RuntimeError("Run python -m app.bootstrap to create fresh local credentials")
if len({os.environ[k + "_PASSWORD"] for k in ("LUNA", "RIVER", "OPS")}) != 3:
    raise RuntimeError("Use separate operator credentials")


def login(name, password):
    if name not in ("luna", "river", "ops"):
        raise HTTPException(401)
    expected = os.environ[name.upper() + "_PASSWORD"]
    if not secrets.compare_digest(password.encode(), expected.encode()):
        raise HTTPException(401)
    return jwt.encode(
        {"sub": name, "exp": int(time.time()) + 1800, "aud": "studio"},
        KEY,
        algorithm="HS256",
    )


def identity(request: Request):
    auth = request.headers.get("authorization", "")
    if not auth.startswith("Bearer "):
        raise HTTPException(401)
    try:
        return jwt.decode(
            auth[7:],
            KEY,
            algorithms=["HS256"],
            audience="studio",
            options={"require": ["sub", "exp"]},
        )["sub"]
    except jwt.InvalidTokenError:
        raise HTTPException(401) from None


class Window:
    def __init__(self):
        self.hits = defaultdict(deque)
        self.lock = Lock()

    def allow(self, key, limit, seconds=60):
        now = time.monotonic()
        with self.lock:
            if len(self.hits) >= 4096 and key not in self.hits:
                expired = [
                    k for k, v in self.hits.items() if not v or now - v[-1] >= 60
                ]
                for k in expired:
                    del self.hits[k]
                if len(self.hits) >= 4096:
                    return False
            bucket = self.hits[key]
            while bucket and now - bucket[0] >= seconds:
                bucket.popleft()
            if len(bucket) >= limit:
                return False
            bucket.append(now)
            return True
