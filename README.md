# FrameLab

A small video-generation simulator built for the EDXSO DevSecOps assignment. The browser submits a request, the API reserves one fictional credit and a separate worker processes it for 30 seconds. A successful completion posts one charge.

**Review status** — Local source and early evidence. The final revision still needs its acceptance run. No AWS resources or public repository have been created.

## Start here

Use Python 3.14, Docker Compose v2 and Linux containers. From a fresh checkout:

```sh
python bootstrap.py
docker compose build api
docker compose up -d --no-build --wait
```

Open http://127.0.0.1:8080. Sign in as luna or river with the matching password generated in .env. Use ops in another tab for the dashboard. Never share .env. If Docker is unavailable, follow the direct Python launcher steps in [operations](docs/operations.md).

## Read the code in this order

1. [Browser](web/app.js) sends one UUID per user action and reuses it on uncertain retries.
2. [API](api.py) validates the session, checks limits and returns HTTP 202 with an ID. GET /api/jobs/{id} checks the signed owner.
3. [Ledger](core.py) stores the durable queue and charges in the same SQLite database. BEGIN IMMEDIATE serializes the balance check and reservation. A unique owner/key pair handles replay.
4. [Worker](worker.py) claims a job under a 110-second lease, commits the claim and sleeps outside the transaction. Attempt number and expiry fence out stale workers. Only the valid attempt can mark success and insert the unique charge in one commit.
5. [Monitor](monitor.py) computes request rate, 5xx percentage, p95 latency, queue depth, worker health and failed-job percentage. An operator screen and JSON events surface alerts.
6. [Infrastructure](infra/README.md) describes the optional private AWS topology. [Edge rules](edge/README.md) cover the Nginx and Cloudflare boundary.

Available credits equal three minus posted charges minus queued or running jobs. Failures release holds. Three failed attempts leave a terminal failed row for review. An expired lease requeues the job until that limit. Waiting jobs older than 15 minutes fail. Both the API supervisor and the worker reconcile state. If both stop, reconciliation resumes on restart. The simulator guarantees at most one local charge per job. A real external provider would need its own idempotency and reconciliation protocol.

## Assignment map

| Task | Implementation and evidence | Review remaining |
|---|---|---|
| 1. Jobs | core.py, api.py, worker.py, [crash exercise](evidence/recovery.json) | Rerun tests on final revision |
| 2. Infrastructure | Dockerfile, compose.yaml, scripts, infra | Compose smoke and Terraform validation |
| 3. Monitoring | [Dashboard](evidence/live.png), [worker alert](evidence/alert.png), [completion](evidence/completed.png) | Refresh captures and add system drawing |
| 4. Load | [Preliminary results](docs/load.md), load.js, k6lab.py | Run both k6 profiles and record results |
| 5. Incident | [Two-page postmortem](docs/postmortem.pdf) | Review actions and refund plan |
| 6. Security | [Assessment](docs/assessment.html), [findings](docs/security.md), security.py, edge | Retest F01 and F02, add trust drawing |
| 7. Automation | [Workflow](.github/workflows/checks.yml), [response runbook](docs/operations.md) | Inspect actual scan results and enforce required checks |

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

Draw the system and trust boundaries from the final setup. Distinguish local services from planned cloud services. Include the findings map and both retests. Review [AI use](docs/AI-use.md), record personal verification, then publish only when approved. Confirm public links in a signed-out browser and use the submission form from the invitation. Check the stated 72-hour deadline against the actual receipt time.


