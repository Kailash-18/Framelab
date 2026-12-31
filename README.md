
# FrameLab

FrameLab simulates a 30-second video job. The API returns a job ID immediately. A worker processes the job in the background and posts one credit charge on success. If the browser retries with the same request key, the API returns the original job ID.

## Repository guide

| Folder | Contents |
|---|---|
| [app](app/) | HTTP API, job queue, worker, monitoring and local startup |
| [monitoring](monitoring/) | Grafana dashboard, Prometheus rules, Alertmanager and Node Exporter |
| [requirements](requirements/) | Runtime and test dependencies |
| [web](web/) | Video studio and operations dashboard |
| [db](db/) | PostgreSQL schema, role permissions and initialization |
| [edge](edge/) | Nginx configuration and Cloudflare rules |
| [tests](tests/) | Ledger, recovery, browser, security and load checks |
| [deploy](deploy/) | Application Dockerfile and Compose overrides for CI and AWS |
| [.github](.github/) | GitHub Actions workflows and dependency updates |
| [registry](registry/) | Terraform for private ECR repositories |
| [infra](infra/) | Terraform for networking, EC2, RDS and optional Jenkins |
| [scripts](scripts/) | Image publishing, local releases and AWS cleanup |
| [docs](docs/) and [evidence](evidence/) | Reports, diagrams and recorded results |

Compose loads the two root YAML files together for local development. Jenkins reads the root [Jenkinsfile](Jenkinsfile).

## Run locally

From the repository root with Python 3.14 and Docker Compose v2:

```sh
python -m app.bootstrap
docker compose build api edge postgres
docker compose up -d --no-build --wait --wait-timeout 120
```

Open [FrameLab](http://127.0.0.1:8080). Use the password from your local `.env` file.

| Account | Password variable | What to try |
|---|---|---|
| Kailash | `LUNA_PASSWORD` | Submit a job and watch the credit hold become a charge |
| Kishore | `RIVER_PASSWORD` | Check that a second account has its own balance |
| Operations | `OPS_PASSWORD` | Follow queue depth, worker status and alerts in another tab |

Stop with `docker compose down`. The PostgreSQL volume retains the ledger. For the SQLite version without Docker, see [local setup](docs/operations.md).

## Monitoring

On AWS, [FrameLab fleet](monitoring/README.md#aws) puts logs from Loki and metrics from Thanos on one Grafana dashboard. Both use private S3 storage. The local stack below works without AWS.

To start the optional stack after building the API, run the following from the repository root.

```sh
python -m app.bootstrap
docker compose -f compose.yaml -f compose.override.yaml -f monitoring/compose.yaml up -d --build --wait
```

Open [FrameLab operations](http://127.0.0.1:3000/d/framelab) as `admin` using the password in `secrets/grafana_password`. See the [monitoring runbook](monitoring/README.md) for AWS setup and alert checks.

## Review the work

- [Architecture](docs/architecture.md) and [AWS deployment](docs/deployment.md)
- [Worker recovery](evidence/recovery.json) and [load comparison](docs/load.md)
- [Dashboard](evidence/live.png), [worker alert](evidence/alert.png) and [completed job](evidence/completed.png)
- [Incident postmortem](docs/postmortem.pdf) and [operations runbook](docs/operations.md)
- [Security summary](docs/assessment.html), [findings](docs/security.md), [browser agent assessment](docs/ai-browser-agent-defense.md) and [AI disclosure](docs/AI-use.md)
- [GitHub Actions](.github/workflows/checks.yml) and [Jenkins pipeline](Jenkinsfile)

The linked earlier browser, recovery and security checks used SQLite. See [load comparison](docs/load.md) for hosted k6 results. [Release checks #7](https://github.com/Kailash-18/Framelab/actions/runs/53007053868) passed on 8ce0bd1, including image scans and worker alert recovery. The existing EC2 Compose demo was updated and health checked; an authenticated API check submitted a simulated job, retried idempotently, and observed completion with one credit charged; the Grafana dashboard API returned 200. The browser journey was not retested. The optional Terraform AWS stack remains undeployed. The simulator produces job status and credit entries only.

## Run the checks

Use a fresh Python environment from the repository root.

```sh
python -m pip install -r requirements/test.txt
python -m pytest -q
python -m tests.recovery
python -m tests.security
python -m tests.capture
python -m tests.k6lab
```

Browser capture uses Chrome by default. The load comparison requires k6. Run `python -m tests.smoke` separately against a fresh local Compose stack. It uses one credit.
