# Load test

## Preliminary local measurement

Source: evidence/burst.json. One 50-thread HTTPX burst per profile. Each synthetic user had a distinct signed token and idempotency key. A barrier released all users together against a fresh loopback Uvicorn process. One separate worker process slept 30 seconds per job. Both runs started with an empty SQLite database. No reverse proxy or cloud services participated.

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

The first bottleneck was worker capacity. Two slots could process only two simulated jobs per 30-second interval. Eight slots finished four times as many jobs by 62 seconds. Submission throughput fell slightly and p95 increased. A single burst cannot establish the cause. No terminal failures were observed by the cutoff. The remaining jobs were not observed to completion.

## Required k6 comparison — pending

Install k6 and the test dependencies, then run python k6lab.py from the repository root. The script uses only temporary loopback servers. It issues 50 short-lived tokens outside the timed section. Each virtual user submits one request. Check the two k6 summaries and queue snapshots in artifacts. Collect k6 version, OS, logical processors, memory, runtime versions and commit ID. CI also records runner.txt.

Report HTTP request rate, median, p95, failed requests, accepted count and queue samples separately for each profile. k6's request rate and HTTPX's accepted-per-burst rate use different time windows. Preserve both reports. Never relabel the table above as k6 output.

