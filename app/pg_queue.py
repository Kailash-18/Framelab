"""PostgreSQL ledger. Each service receives its own login."""
import os
import uuid
import socket
from pathlib import Path
from contextlib import contextmanager


def enabled():
    return bool(os.getenv("FRAMELAB_PG_DSN") or os.getenv("PGHOST"))


@contextmanager
def connection(owner=None):
    import psycopg

    password_file = os.getenv("PG_PASSWORD_FILE")
    options = {"password": Path(password_file).read_text().strip()} if password_file else {}
    with psycopg.connect(os.getenv("FRAMELAB_PG_DSN", ""), connect_timeout=5, **options) as c:
        c.execute("SET LOCAL search_path = pg_catalog, public")
        if owner is not None:
            c.execute("SELECT set_config('app.current_owner', %s, true)", (owner,))
        yield c


def ping():
    with connection() as c:
        c.execute("SELECT 1 FROM jobs LIMIT 1")


def _credits(c, owner):
    charged, held = c.execute("""
        SELECT (SELECT count(*) FROM charges WHERE owner=%s),
               (SELECT count(*) FROM jobs WHERE owner=%s AND state IN ('queued','running'))
    """, (owner, owner)).fetchone()
    return {"charged": charged, "available": 3 - held - charged}


def account(owner):
    with connection(owner) as c:
        return _credits(c, owner)


def enqueue(owner, key):
    with connection(owner) as c:
        c.execute("SELECT pg_advisory_xact_lock(hashtext(%s))", (owner,))
        old = c.execute("SELECT id FROM jobs WHERE owner=%s AND nonce=%s",
                        (owner, str(key))).fetchone()
        if old:
            return old[0]
        if _credits(c, owner)["available"] <= 0:
            return None
        jid = uuid.uuid4().hex
        c.execute("INSERT INTO jobs(id,owner,nonce,state) VALUES(%s,%s,%s,'queued')",
                  (jid, owner, str(key)))
        return jid


def read_job(owner, jid):
    with connection(owner) as c:
        row = c.execute("SELECT id,state,attempt FROM jobs WHERE id=%s AND owner=%s",
                        (jid, owner)).fetchone()
        return dict(zip(("id", "state", "attempt"), row)) if row else None


def claim():
    with connection() as c:
        return c.execute("""
            WITH next_job AS (
                SELECT id FROM jobs WHERE state='queued'
                AND created_at >= now() - interval '15 minutes' AND attempt < 3
                ORDER BY created_at, id LIMIT 1 FOR UPDATE SKIP LOCKED
            )
            UPDATE jobs j SET state='running', attempt=attempt+1,
                lease_until=clock_timestamp()+interval '110 seconds'
            FROM next_job WHERE j.id=next_job.id RETURNING j.id,j.attempt
        """).fetchone()


def finish(jid, attempt, ok):
    state = "done" if ok else ("failed" if attempt >= 3 else "queued")
    with connection() as c:
        row = c.execute("""
            UPDATE jobs SET state=%s, lease_until=NULL
            WHERE id=%s AND state='running' AND attempt=%s AND lease_until>clock_timestamp()
            RETURNING owner
        """, (state, jid, attempt)).fetchone()
        if row and ok:
            c.execute("INSERT INTO charges(job_id,owner) VALUES(%s,%s)", (jid, row[0]))
        return int(bool(row))


def heartbeat():
    with connection() as c:
        c.execute("""
            UPDATE jobs SET lease_until=NULL, state=CASE
                WHEN attempt>=3 OR created_at<now()-interval '15 minutes' THEN 'failed'
                ELSE 'queued' END
            WHERE (state='running' AND lease_until<=now())
               OR (state='queued' AND created_at<now()-interval '15 minutes')
        """)
        c.execute("""
            INSERT INTO worker_pulse(worker_id) VALUES(%s)
            ON CONFLICT(worker_id) DO UPDATE SET seen_at=now()
        """, (socket.gethostname(),))


def online():
    with connection() as c:
        return c.execute("""
            SELECT EXISTS(SELECT 1 FROM worker_pulse
            WHERE worker_id=%s AND seen_at>now()-interval '15 seconds')
        """, (socket.gethostname(),)).fetchone()[0]


def active_workers():
    with connection() as c:
        return c.execute("SELECT count(*) FROM worker_pulse WHERE seen_at>now()-interval '15 seconds'").fetchone()[0]


def stats():
    with connection() as c:
        return dict(c.execute("SELECT state,total FROM public.framelab_counts()").fetchall())
