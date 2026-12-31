"""SQLite is the local fallback. A row in queued/running state is a hold."""

import contextlib
import json
import os
import sqlite3
import time
import uuid


from app import pg_queue


def log(event, **fields):
    print(json.dumps(dict(ts=time.time(), event=event, **fields)), flush=True)


@contextlib.contextmanager
def db(write=False):
    c = sqlite3.connect(os.environ.get("DB", "studio.db"), timeout=15)
    c.row_factory = sqlite3.Row
    try:
        with c:
            if write:
                c.execute("BEGIN IMMEDIATE")
            yield c
    finally:
        c.close()


def init():
    if pg_queue.enabled():
        return pg_queue.ping()
    with db() as c:
        c.execute("PRAGMA journal_mode=WAL")
        c.executescript("""
        CREATE TABLE IF NOT EXISTS jobs(
          id TEXT PRIMARY KEY, owner TEXT NOT NULL, nonce TEXT NOT NULL,
          state TEXT NOT NULL, created REAL, lease REAL DEFAULT 0, attempt INTEGER DEFAULT 0,
          UNIQUE(owner,nonce));
        CREATE INDEX IF NOT EXISTS pending ON jobs(state,created);
        CREATE TABLE IF NOT EXISTS charges(job TEXT PRIMARY KEY, owner TEXT, posted REAL);
        CREATE TABLE IF NOT EXISTS pulse(id INTEGER PRIMARY KEY, seen REAL);
        """)


def balance(c, owner):
    return (
        3
        - c.execute("SELECT count(*) FROM charges WHERE owner=?", (owner,)).fetchone()[
            0
        ]
        - c.execute(
            "SELECT count(*) FROM jobs WHERE owner=? AND state IN ('queued','running')",
            (owner,),
        ).fetchone()[0]
    )


def enqueue(owner, key):
    if pg_queue.enabled():
        return pg_queue.enqueue(owner, key)
    with db(True) as c:
        old = c.execute(
            "SELECT id FROM jobs WHERE owner=? AND nonce=?", (owner, key)
        ).fetchone()
        if old:
            return old[0]
        if balance(c, owner) < 1:
            return None
        jid = uuid.uuid4().hex
        c.execute(
            "INSERT INTO jobs(id,owner,nonce,state,created) VALUES(?,?,?,'queued',?)",
            (jid, owner, key, time.time()),
        )
        return jid


def reap(c, now):
    c.execute(
        """UPDATE jobs SET state='failed' WHERE
        (state='running' AND lease<=? AND attempt>=3)
        OR (state='queued' AND created<?)""",
        (now, now - 900),
    )
    c.execute(
        "UPDATE jobs SET state='queued' WHERE state='running' AND lease<=?", (now,)
    )


def claim():
    if pg_queue.enabled():
        item = pg_queue.claim()
        if item:
            log("claimed", job=str(item[0]), attempt=item[1])
        return item
    now = time.time()
    with db(True) as c:
        reap(c, now)
        row = c.execute(
            "SELECT id,attempt FROM jobs WHERE state='queued' ORDER BY created LIMIT 1"
        ).fetchone()
        if row:
            jid, n = row
            c.execute(
                "UPDATE jobs SET state='running',attempt=attempt+1,lease=? WHERE id=?",
                (now + 110, jid),
            )
            log("claimed", job=jid, attempt=n + 1)
            return jid, n + 1


def finish(jid, n, ok):
    if pg_queue.enabled():
        changed = pg_queue.finish(jid, n, ok)
        state = "done" if ok else ("failed" if n >= 3 else "queued")
        log(state if changed else "stale", job=str(jid), attempt=n)
        return changed
    with db(True) as c:
        state = "done" if ok else ("failed" if n >= 3 else "queued")
        changed = c.execute(
            """UPDATE jobs SET state=? WHERE id=? AND state='running'
                             AND attempt=? AND lease>?""",
            (state, jid, n, time.time()),
        ).rowcount
        if changed and ok:
            c.execute(
                "INSERT INTO charges SELECT id,owner,? FROM jobs WHERE id=?",
                (time.time(), jid),
            )
    log(state if changed else "stale", job=jid, attempt=n)
    return changed


def read_job(owner, jid):
    """Deny base table reads outside the scoped view on this connection."""
    if pg_queue.enabled():
        return pg_queue.read_job(owner, jid)
    with db() as c:
        c.create_function("current_owner", 0, lambda: owner)
        c.execute(
            "CREATE TEMP VIEW mine AS SELECT id,state,attempt FROM jobs WHERE owner=current_owner()"
        )
        c.execute("PRAGMA query_only=ON")
        c.set_authorizer(read_policy)
        return c.execute("SELECT * FROM mine WHERE id=?", (jid,)).fetchone()


def read_policy(op, table, column, schema, source):
    if (
        op == sqlite3.SQLITE_READ
        and table != "mine"
        and not (table == "jobs" and source == "mine")
    ):
        return sqlite3.SQLITE_DENY
    if op not in (sqlite3.SQLITE_SELECT, sqlite3.SQLITE_READ, sqlite3.SQLITE_FUNCTION):
        return sqlite3.SQLITE_DENY
    return sqlite3.SQLITE_OK
