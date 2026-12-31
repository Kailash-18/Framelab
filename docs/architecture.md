# How a job runs

The browser sends a request key to `POST /api/generate`. The API checks the session and available credits, reserves a credit and returns HTTP 202 with a job ID. The browser polls the job until it finishes.

![System architecture](diagrams/system-architecture.svg)

## Recovery and billing

The [PostgreSQL queue](../app/pg_queue.py) serializes reservations per account. A unique account and request key prevent duplicate jobs. Workers use row locks with `SKIP LOCKED` to claim separate jobs. The 30-second simulation runs outside the database transaction.

A worker has 110 seconds to finish. If its lease expires, the job can be retried. The attempt number prevents a late result from charging twice. The worker releases the hold after three failed attempts or when a queued job is over 15 minutes old.

## Deployment boundaries

![Trust boundaries](diagrams/security-trust-boundaries.svg)

The [EC2 check](../result/) used Compose on one instance. An authenticated request and its retry produced one completed job and one charge. The browser screenshots show local checks.

Each API process tracks its own HTTP metrics and rate limits. The optional Thanos setup combines metrics across hosts. It does not share rate limits.

The [Terraform configuration](../infra/) supports private instances, RDS and two-zone failover. The EC2 check did not verify that configuration, S3 archival, Cloudflare rules or Jenkins.
