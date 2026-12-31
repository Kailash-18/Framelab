import asyncio
import contextlib
import json
import os
import secrets
import time
import uuid
from pathlib import Path

from fastapi import Depends, FastAPI, Header, HTTPException, Request
from fastapi.responses import FileResponse, JSONResponse, Response
from pydantic import BaseModel, Field

from app import access
from app import core
from app import monitor
from app import pg_queue
from app.telemetry import service_token

web = Path(__file__).resolve().parents[1] / "web"
limits = access.Window()


def target_ok():
    try:
        return json.loads((web / "config.json").read_text()) == {"base": "/api"}
    except (OSError, ValueError):
        return False


def reconcile():
    if pg_queue.enabled():
        return  # PostgreSQL recovery runs under the worker role.
    with core.db(True) as c:
        core.reap(c, time.time())


async def supervise():
    previous = set()
    while True:
        try:
            await asyncio.to_thread(reconcile)
            current = set(
                (await asyncio.to_thread(monitor.overview, target_ok()))["alerts"]
            )
            for alert in current - previous:
                core.log("firing", alert=alert)
            for alert in previous - current:
                core.log("resolved", alert=alert)
            previous = current
        except Exception as exc:
            core.log("monitor_error", kind=type(exc).__name__)
        await asyncio.sleep(5)


@contextlib.asynccontextmanager
async def lifespan(app):
    core.init()
    task = asyncio.create_task(supervise())
    yield
    task.cancel()
    with contextlib.suppress(asyncio.CancelledError):
        await task


app = FastAPI(lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)


@app.middleware("http")
async def audit(request: Request, call_next):
    start = time.perf_counter()
    rid = uuid.uuid4().hex
    request.state.rid = rid
    path = request.url.path
    ip = request.client.host
    # Compose delegates address-based limits to its sole public ingress.
    direct = os.getenv("FRAMELAB_EDGE_LIMITS") != "1"
    if request.method not in {"GET", "POST"} or ".." in path or len(path) > 120:
        response = Response(status_code=403)
    elif direct and path == "/api/login" and not limits.allow(("login", ip), 10):
        response = Response(status_code=429)
    elif direct and path == "/" and not limits.allow(("page", ip), 30):
        response = Response(status_code=429)
    else:
        try:
            response = await call_next(request)
        except Exception as exc:
            core.log("error", request=rid, kind=type(exc).__name__)
            response = Response(status_code=500)
    ms = round((time.perf_counter() - start) * 1000, 2)
    route = getattr(request.scope.get("route"), "path", "blocked")
    if response.status_code >= 400 or path not in {"/metrics", "/health", "/api/ops"}:
        monitor.record(response.status_code, ms)
    core.log("http", request=rid, route=route, status=response.status_code, ms=ms)
    response.headers.update(
        {
            "X-Request-ID": rid,
            "Cache-Control": "no-store",
            "X-Content-Type-Options": "nosniff",
            "Referrer-Policy": "no-referrer",
            "Content-Security-Policy": "default-src 'self'; img-src 'self' data:; frame-ancestors 'none'; base-uri 'none'; object-src 'none'",
        }
    )
    return response


@app.get("/")
def index():
    return FileResponse(web / "index.html")


@app.get("/assets/{name}")
def static(name: str):
    if name not in {"app.js", "style.css", "config.json"}:
        raise HTTPException(404)
    return FileResponse(web / name)


@app.get("/health")
def health():
    if pg_queue.enabled():
        pg_queue.ping()
    else:
        with core.db() as c:
            c.execute("SELECT count(*) FROM pulse").fetchone()
    if not target_ok():
        raise HTTPException(503)
    return {"ok": True}


@app.get("/metrics")
def metrics(request: Request):
    if not service_token(request, "metrics_token") and access.identity(request) != "ops":
        raise HTTPException(403)
    return Response(monitor.export(target_ok()), media_type="text/plain")


class Credentials(BaseModel):
    name: str = Field(max_length=32)
    password: str = Field(max_length=128)


@app.post("/api/login")
def signin(data: Credentials):
    return {"token": access.login(data.name, data.password)}


@app.get("/api/ops")
def dashboard(user=Depends(access.identity)):
    if user != "ops":
        raise HTTPException(403)
    return monitor.overview(target_ok())


@app.get("/api/me")
def account(user=Depends(access.identity)):
    if pg_queue.enabled():
        return pg_queue.account(user)
    with core.db() as c:
        return {
            "available": core.balance(c, user),
            "charged": c.execute(
                "SELECT count(*) FROM charges WHERE owner=?", (user,)
            ).fetchone()[0],
        }


@app.post("/api/generate", status_code=202)
def generate(
    request: Request,
    idempotency_key: uuid.UUID = Header(),
    user=Depends(access.identity),
):
    if user == "ops":
        raise HTTPException(403)
    if not limits.allow(("create", user), 10):
        raise HTTPException(429)
    jid = core.enqueue(user, str(idempotency_key))
    if not jid:
        raise HTTPException(409, "No available credits")
    core.log("accepted", request=request.state.rid, job=jid)
    return {"id": jid}


@app.get("/api/jobs/{jid}")
def status(jid: str, user=Depends(access.identity)):
    if not limits.allow(("status", user), 90):
        raise HTTPException(429)
    row = core.read_job(user, jid)
    if not row:
        raise HTTPException(404)
    return dict(row)


@app.get("/api/examples")
def examples(request: Request, user=Depends(access.identity)):
    if not limits.allow(("examples", user), 12):
        raise HTTPException(429)
    if not limits.allow(("burst", user), 5, 10):
        import jwt

        ticket = request.headers.get("x-challenge", "")
        try:
            decoded = jwt.decode(
                ticket, access.KEY, algorithms=["HS256"], audience="challenge"
            )
            valid = (
                decoded["sub"] == user
                and time.time() >= decoded["ready"]
                and limits.allow(("ticket", decoded["id"]), 1)
            )
        except jwt.InvalidTokenError:
            valid = False
        if not valid:
            now = int(time.time())
            token = jwt.encode(
                {
                    "sub": user,
                    "aud": "challenge",
                    "ready": now + 3,
                    "exp": now + 15,
                    "id": secrets.token_hex(8),
                },
                access.KEY,
                algorithm="HS256",
            )
            return JSONResponse({"retry_after": 3, "challenge": token}, status_code=429)
    return {"examples": ["Paper kite", "Ceramic mug", "Bicycle"]}

