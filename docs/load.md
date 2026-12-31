# Load test

## Preliminary local HTTPX measurement

Source: `evidence/burst.json`. One 50-thread HTTPX burst per profile. Each synthetic user had a distinct signed token and idempotency key. A barrier released all users together against a fresh loopback Uvicorn process. One separate worker process slept 30 seconds per job. Both runs started with an empty SQLite database. No reverse proxy or cloud services participated.

Windows 11 build 26300, AMD64, 16 logical CPUs. Python 3.14.2, SQLite 3.50.4, HTTPX 0.28.1, Uvicorn 0.54.0, FastAPI 0.146.0. The browser test overlapped part of the local measurement period. Host contention was not controlled.

| Measurement | 2 slots | 8 slots |
|---|---:|---:|
| Accepted / unique IDs | 50 / 50 | 50 / 50 |
| Failed submissions | 0 | 0 |
| Accepted per second during burst | 27.15 | 25.75 |
| Median response, ms | 298.71 | 226.43 |
| p95 response, ms | 1611.12 | 1718.20 |
| Waiting at 2 / 32 / 62 s | 48 / 46 / 44 | 42 / 34 / 26 |
| Completed by 62 s | 4 | 16 |
| Charges by 62 s | 4 | 16 |

These values are preliminary HTTPX measurements, not k6 results. They use SQLite and do not establish AWS or PostgreSQL capacity.

## k6 comparison - pending

`k6` is not installed in the current environment, so `python k6lab.py` was not run. Install k6 and the test dependencies, then run from the repository root. The script uses temporary loopback servers, issues 50 short-lived tokens outside the timed section, and records two and eight worker-slot profiles under `artifacts/`. Keep the k6 summaries and queue snapshots together with runner details. Do not relabel the HTTPX table above as k6 output.
