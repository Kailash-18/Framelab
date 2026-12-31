import math
import os
import time
from collections import Counter, deque
from threading import Lock

from prometheus_client import Counter as Metric
from prometheus_client import Gauge, Histogram, generate_latest

from app.core import db
from app import pg_queue

requests = Metric("studio_requests", "HTTP responses", ["status"])
latency = Histogram("studio_seconds", "Request time")
depth = Gauge("studio_queue", "Waiting jobs")
heartbeat = Gauge("studio_worker_up", "Recent worker pulse")
failure = Gauge("studio_failed_fraction", "Fraction of terminal jobs failed")
target = Gauge("studio_target_ok", "Relative production API path")
history = deque(maxlen=10000)
lock = Lock()


def record(status, ms):
    requests.labels(str(status)).inc()
    latency.observe(ms / 1000)
    with lock:
        history.append((time.time(), status, ms))


def overview(config_ok):
    now = time.time()
    if pg_queue.enabled():
        states = Counter(pg_queue.stats())
        active = pg_queue.active_workers()
        up = active >= max(1, int(os.getenv("EXPECTED_WORKERS", "1")))
    else:
        with db() as c:
            states = Counter(
                dict(c.execute("SELECT state,count(*) FROM jobs GROUP BY state"))
            )
            last = c.execute("SELECT max(seen) FROM pulse").fetchone()[0]
        up = bool(last and now - last < 15)
        active = int(up)
    with lock:
        sample = [item for item in history if item[0] > now - 60]
    codes = Counter(code for _, code, _ in sample)
    times = sorted(t for _, _, t in sample)
    n = len(times)
    failed = states["failed"] / max(1, states["done"] + states["failed"])
    errors = sum(v for k, v in codes.items() if k >= 500)
    alerts = []
    if not config_ok:
        alerts.append("API target invalid · roll back frontend")
    if not up:
        alerts.append("Worker offline · inspect worker logs")
    if states["queued"] > 20:
        alerts.append("Queue above 20 · check capacity")
    if failed > 0.05:
        alerts.append("Job failures above 5% · inspect failed jobs")
    if codes[401] + codes[403] >= 5:
        alerts.append("Access denied repeatedly · review request IDs")
    if codes[429] >= 3:
        alerts.append("Rate limit triggered · inspect traffic")
    if errors >= 3:
        alerts.append("API errors · review latest release")
    depth.set(states["queued"])
    heartbeat.set(up)
    failure.set(failed)
    target.set(config_ok)
    return dict(
        rps=round(n / 60, 2),
        error=round(errors * 100 / max(1, n), 1),
        p95=round(times[math.ceil(n * 0.95) - 1], 1) if n else 0,
        queued=states["queued"],
        running=states["running"],
        done=states["done"],
        failed=round(failed * 100, 1),
        active_workers=active,
        worker="Online" if up else "Offline",
        alerts=alerts,
        codes=dict(codes),
        requests=n,
    )


def export(ok):
    overview(ok)
    return generate_latest()
