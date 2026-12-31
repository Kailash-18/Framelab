# FrameLab

FrameLab simulates a 30-second video job. The API returns a job ID immediately. A worker charges one credit when the job succeeds. Retrying the same request returns the original job ID.

## Run locally

With Python 3.14 and Docker Compose installed, run

```sh
python -m app.bootstrap
docker compose build api edge postgres
docker compose up -d --no-build --wait --wait-timeout 120
```

Open [FrameLab](http://127.0.0.1:8080). Use the password in `.env` for Kailash (`LUNA_PASSWORD`), Kishore (`RIVER_PASSWORD`) or Operations (`OPS_PASSWORD`). Stop the stack with `docker compose down`.

## Results

[Screenshots and release checks](result/) · [Load tests](docs/load.md) · [Security findings](docs/security.md) · [Incident report](docs/postmortem.pdf)

[Architecture](docs/architecture.md) · [Operations](docs/operations.md) · [Monitoring](monitoring/) · [AWS deployment](docs/deployment.md) · [AI disclosure](docs/AI-use.md)
