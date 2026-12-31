# How a job runs

The browser sends a request key to `POST /api/generate`. The API checks the session and available credits, reserves a credit and returns HTTP 202 with a job ID. The browser polls the job until it finishes.

![System architecture](diagrams/system-architecture.svg)

## Recovery and billing

The [PostgreSQL queue](../app/pg_queue.py) serializes reservations per account. A unique account and request key prevent duplicate jobs. Workers use row locks with `SKIP LOCKED` to claim separate jobs. The 30-second simulation runs outside the database transaction.

A worker has 110 seconds to finish. If its lease expires, another worker can retry. The attempt number prevents an old worker from posting a result. Completion and the unique charge commit together. Three failed attempts or a queue wait over 15 minutes release the hold.

## Deployment boundaries

![Trust boundaries](diagrams/security-trust-boundaries.svg)

Local Compose runs Nginx, FastAPI, a worker and PostgreSQL. The AWS profile replaces the local database with private RDS. In HA mode, the load balancer routes traffic to two or three private EC2 hosts across two zones. Each runs one API and one worker with eight slots. Each zone has its own NAT gateway.

The database holds shared job state. HTTP counters and rate limits are local to each API process. The dashboard cannot provide a fleet-wide view of HTTP traffic. Cloudflare and Jenkins require separate setup.
