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

At 62 seconds eight slots had completed 16 jobs compared with four for two slots. Submission latency did not improve. The remaining jobs were still in progress or queued at the cutoff. This single SQLite run cannot establish production capacity.

## Hosted k6 comparison
GitHub Actions Release checks #6, commit ec3b9c5afbdea1d51c6865d6be4a6ff9d1ba26aa: the load job passed. The overall workflow failed in image verification, so this is not a passing release. Source: https://github.com/Kailash-18/Framelab/actions/runs/52987787704.

Raw summaries, queue samples and runner details are in `evidence/hosted-k6-ec3b9c5/`.

`python -m tests.k6lab` ran with k6 v2.4.0 and Python 3.14.10 on an Ubuntu 24.04 GitHub-hosted VM with 4 logical CPUs. Each profile used an isolated loopback server and empty SQLite database, 50 distinct synthetic users and 30-second simulated jobs. This does not exercise Compose, PostgreSQL, the proxy or AWS and does not establish production capacity.

| Measurement | 2 slots | 8 slots |
| --- | ---: | ---: |
| Accepted jobs / HTTP failures | 50 / 0 | 50 / 0 |
| Submission requests per second | 133.68 | 132.80 |
| HTTP request median, ms | 82.80 | 87.93 |
| HTTP request p95, ms | 194.36 | 196.60 |
| Queued at 32 / 62 s | 46 / 44 | 34 / 26 |
| Done and charged at 32 / 62 s | 2 / 4 | 8 / 16 |

At 62 seconds, eight slots completed 16 jobs versus four for two slots; the remaining jobs were queued or running. Submission latency did not improve. Reproduce with `python -m tests.k6lab` with k6 on PATH.