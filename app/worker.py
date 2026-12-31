import os
import time
from concurrent.futures import ThreadPoolExecutor

from app import pg_queue
from app.core import claim, db, finish, init, log


def consume():
    while True:
        item = claim()
        if not item:
            time.sleep(0.5)
            continue
        try:
            time.sleep(30)
        except Exception:
            finish(*item, False)
        else:
            finish(*item, True)


if __name__ == "__main__":
    init()
    workers = int(os.getenv("SLOTS", "8"))
    with ThreadPoolExecutor(workers) as pool:
        futures = [pool.submit(consume) for _ in range(workers)]
        while True:
            for f in futures:
                if f.done():
                    log("worker_fault")
                    os._exit(1)
            if pg_queue.enabled():
                pg_queue.heartbeat()
            else:
                with db(True) as c:
                    c.execute("INSERT OR REPLACE INTO pulse VALUES(1,?)", (time.time(),))
            time.sleep(3)
