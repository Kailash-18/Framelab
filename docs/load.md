# Load test

## Hosted k6 comparison

The measurements below come from [run #6](https://github.com/Kailash-18/Framelab/actions/runs/52987787704) at `ec3b9c5`. The load test passed, but image verification failed. The [release screenshot](../result/release-checks.png) shows [run #9](https://github.com/Kailash-18/Framelab/actions/runs/53009336284) at `b78abb3`, where all six jobs passed.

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

Worker capacity was the first bottleneck. Both runs accepted all 50 submissions without HTTP failures. After 62 seconds, increasing concurrency from two to eight slots cut the waiting queue from 44 to 26 jobs and raised completions from 4 to 16. Submission latency stayed roughly the same.

To reproduce the comparison, put k6 on PATH and run `python -m tests.k6lab`.
