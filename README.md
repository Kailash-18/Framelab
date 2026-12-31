# FrameLab

A small video-generation simulator built for the EDXSO DevSecOps assignment. The browser submits a request, the API reserves one fictional credit and a separate worker processes it for 30 seconds. A successful completion posts one charge.

**Review status** — Local source and early evidence. The final revision still needs its acceptance run. No AWS resources or public repository have been created.

[Review notes and outstanding checks](docs/review.md)

## AWS scaling

Deployment is disabled. The [Auto Scaling configuration](infra/README.md) defaults to 1�3 private EC2 hosts. The optional HA profile uses 2�3 hosts, two zonal NAT gateways and Multi-AZ RDS. Neither profile guarantees free usage. AWS failover remains untested.

## Start here

See [the current check results and remaining work](docs/review.md) for evidence scope and deployment prerequisites.

Use Python 3.14, Docker Compose v2 and Linux containers. Run bootstrap.py once per checkout to generate missing local passwords. From a fresh checkout:

```sh
python bootstrap.py
docker compose build api
docker compose up -d --no-build --wait
```

Open http://127.0.0.1:8080. Select an account and use its password from the local .env file.

| Account | Password variable | Access |
|---|---|---|
| Kailash | `LUNA_PASSWORD` | Video studio |
| Kishore | `RIVER_PASSWORD` | Video studio |
| Operations | `OPS_PASSWORD` | Operations dashboard |

Open Operations in another tab to follow a job. Never share .env. If Docker is unavailable, follow the direct Python launcher steps in [operations](docs/operations.md).

## Read the code in this order

1. [Browser](web/app.js) sends one UUID per user action and reuses it on uncertain retries.
2. [API](api.py) validates the session, checks limits and returns HTTP 202 with an ID. GET /api/jobs/{id} checks the signed owner.
3. [PostgreSQL](pg_queue.py) holds jobs, credit reservations, charges and worker heartbeats. Compose runs a local database. AWS uses private RDS. SQLite is reserved for the direct Python lab.
4. [Worker](worker.py) claims a job under a 110-second lease, commits the claim and sleeps outside the transaction. Attempt number and expiry fence out stale workers. Only the valid attempt can mark success and insert the unique charge in one commit.
5. [Monitor](monitor.py) computes request rate, 5xx percentage, p95 latency, queue depth, worker health and failed-job percentage. An operator screen and JSON events surface alerts.
6. [Infrastructure](infra/README.md) describes the optional private AWS topology. [Edge rules](edge/README.md) cover the Nginx and Cloudflare boundary.

Available credits equal three minus posted charges minus queued or running jobs. Failures release holds. Three failed attempts leave a terminal failed row for review. An expired lease requeues the job until that limit. Waiting jobs older than 15 minutes fail. PostgreSQL workers reconcile expired jobs. The SQLite lab also reconciles through the API. If both stop, reconciliation resumes on restart. The simulator guarantees at most one local charge per job. A real external provider would need its own idempotency and reconciliation protocol.

## Assignment map

| Task | Implementation and evidence | Status |
|---|---|---|
| 1. Jobs | [pg_queue.py](pg_queue.py), [core.py](core.py), [api.py](api.py), [worker.py](worker.py), [recovery.json](evidence/recovery.json) | SQLite crash/retry and duplicate-request exercise passed locally. PostgreSQL/RDS recovery is not verified |
| 2. Infrastructure | [Dockerfile](Dockerfile), [compose.yaml](compose.yaml), [db/schema.sql](db/schema.sql), [infra/](infra/README.md) | Compose build/smoke not run: Docker Desktop Linux engine is unavailable |
| 3. Monitoring | [live.png](evidence/live.png), [alert.png](evidence/alert.png), [completed.png](evidence/completed.png), [system-architecture.svg](docs/diagrams/system-architecture.svg) | Screenshots refreshed from the local SQLite browser test; no AWS dashboard or alert was run |
| 4. Load | [load.md](docs/load.md), [burst.json](evidence/burst.json), [load.js](load.js), [k6lab.py](k6lab.py) | Existing 50-user HTTPX burst is preliminary. k6 comparison remains pending; k6 is not installed |
| 5. Incident | [postmortem.pdf](docs/postmortem.pdf), [operations.md](docs/operations.md) | Draft included; independent audit and confirmation against a real incident are pending |
| 6. Security | [security.md](docs/security.md), [security-before.json](evidence/security-before.json), [security-after.json](evidence/security-after.json), [security-trust-boundaries.svg](docs/diagrams/security-trust-boundaries.svg), [AI agent defense](docs/ai-browser-agent-defense.md) | SQLite TestClient retest refreshed. PostgreSQL, proxy and Cloudflare/WAF retests remain pending |
| 7. Automation | [Jenkinsfile](Jenkinsfile), [checks.yml](.github/workflows/checks.yml), [images.yml](.github/workflows/images.yml), [infrastructure.yml](.github/workflows/infrastructure.yml) | Workflow files are present; hosted GitHub Actions and Jenkins have not run |

## Evidence checklist

Use a fresh test environment. Install requirements-test.txt first. Only the smoke check uses the separate Compose stack. Each lab run uses fictional users.

```sh
python -m pytest -q
python security.py
python recovery.py
python -m playwright install chromium
python capture.py
python k6lab.py
python smoke.py
```

The capture script defaults to installed Chrome. Set BROWSER_CHANNEL to an empty string for Playwright Chromium. k6lab.py needs the k6 executable on PATH. The smoke test consumes one synthetic credit and expects a fresh account. Browser, recovery and load outputs go to artifacts, which Git ignores. Review and copy only sanitized results into evidence. The security retest writes evidence/security-after.json. Never commit actual credentials or state.

Draw the system and trust boundaries from the final setup. Distinguish local services from planned cloud services. Include the findings map and both retests. Review [assistance and verification](docs/AI-use.md). Publish only when approved. Confirm public links in a signed-out browser and use the submission form from the invitation. Check the stated 72-hour deadline against the actual receipt time.



[One-command AWS teardown and required settings](infra/README.md#one-command-teardown)

## AWS deployment

Use the [deployment checklist](docs/deployment.md) for the two-zone setup, required account values, image publishing, database initialization, validation and teardown.

