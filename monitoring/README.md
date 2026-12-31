# FrameLab monitoring

Prometheus scrapes the API, Node Exporter and Alertmanager every 15 seconds. Grafana reads Prometheus. Alertmanager groups notifications and sends them to a separate receiver that logs firing and resolved events, even if the API stops. Email and chat delivery are not configured.

## Run locally

Start Docker in Linux container mode. From the repository root, run

```sh
python -m app.bootstrap
docker compose -f compose.yaml -f compose.override.yaml -f monitoring/compose.yaml up -d --build --wait --wait-timeout 180
```

Open [FrameLab operations](http://127.0.0.1:3000/d/framelab). Sign in as `admin` with the initial password from `secrets/grafana_password`. Grafana keeps its login in the data volume after first start. Keep that volume and the secrets directory private. The dashboard shows request rate, server errors, p95 latency, queued jobs, lifetime job failure fraction, worker quorum, frontend configuration, CPU, memory and firing alerts. On Docker Desktop the host charts describe the Linux VM.

## Capture an alert

Use a disposable local stack. Open the studio on port 8080 and submit a job. Capture the dashboard after at least two scrapes. Stop only the worker.

```sh
docker compose -f compose.yaml -f compose.override.yaml -f monitoring/compose.yaml stop worker
docker compose -f compose.yaml -f compose.override.yaml -f monitoring/compose.yaml logs -f alert-receiver
```

Allow about two minutes for the heartbeat to expire and the alert to fire. Capture WorkerOffline in Grafana and the receiver log. Exit the log view with Ctrl+C and restore the worker.

```sh
docker compose -f compose.yaml -f compose.override.yaml -f monitoring/compose.yaml start worker
```

Confirm that quorum returns to 1 and the receiver logs a resolved event. To stop the full local stack without deleting its volumes, replace `start worker` with `down`.

[Alert rules](prometheus/rules.yml) include an invalid frontend API target sustained for 30 seconds. Roll back the frontend configuration and confirm the target gauge recovers. This gauge checks the bundled configuration, not a real browser transaction. Denial and throttle alerts count responses from the API only. Check Nginx logs for traffic rejected at the edge.

## AWS

Use the existing private EC2 Auto Scaling Group. Each instance runs collectors, Grafana and the query services. Fluent Bit forwards structured API, worker, Nginx and alert notifications to Loki. Prometheus uses the instance ID as an external label. Thanos Query reads live sidecars and the Store Gateway reads completed S3 blocks.

Use a Linux AMI with Docker Compose 2.24.4 or newer, systemd, Python 3, AWS CLI, curl and a running SSM agent. The full stack adds about 3 GiB of container limits per host. The example uses 8 GiB m7i-flex.large instances. Review EC2, NAT, S3 and ECR costs first.

1. Follow [deployment](../docs/deployment.md) to apply the registry and seed a fresh application image. The image carries the monitoring files. Rebuild it whenever these files change.
2. With the same registry variables, Bash, Docker, AWS CLI and jq, run `bash scripts/ecr.sh monitoring "metrics-$(git rev-parse --short HEAD)"`. Use a fresh tag for each run. Review the ECR scans and copy the seven-entry `monitoring_digests` map from `artifacts/monitoring.tfvars` into your untracked `infra/terraform.tfvars`. Set `instance_type` there. An empty map disables monitoring. A previous four-entry map only starts the per-host stack.
3. Review the plan for two new S3 buckets and a rolling instance refresh. Follow the deployment guide for database initialization. Boot pulls images by digest and creates separate random secrets on each host. The host timer refreshes Thanos peers every minute and renews a one-hour STS session every 30 minutes. Only the storage namespace receives the temporary S3 credentials. Loki joins its peers on boot. Peer RPC and gossip are private to the application security group and lack transport encryption.
4. Use an authorized Systems Manager session to read `sudo cat /srv/framelab/secrets/grafana_password` privately on the selected host. Open a tunnel from your computer with the Session Manager plugin installed.

```sh
aws ssm start-session --target i-REPLACE --document-name AWS-StartPortForwardingSession --parameters '{"portNumber":["3000"],"localPortNumber":["3000"]}'
```

Open [FrameLab fleet](http://127.0.0.1:3000/d/framelab-fleet) as admin. The first dashboard still shows local metrics. In Grafana Explore, choose Fleet logs and search `{project="framelab"} | json | job="JOB_ID"` to trace a submitted job. Use Fleet metrics with `count by (host_id) (up{job="framelab"})` to check host coverage. On an instance, run Compose as root from `/opt/framelab` with `docker compose --env-file .env --env-file deployment.env ps`.

### Verify storage

Submit a job, check both panels, then wait for a completed block. From the deployment machine with read access to the two buckets and the SSM tunnel open, run `python -m tests.fleet`. Enter the Grafana password at the hidden prompt. The check looks for a metrics block and Loki data in S3 and queries both Grafana data sources. To verify recovery during a planned host replacement, reconnect through a surviving host and query an earlier time range that includes the removed instance.

### Retention and failure modes

Prometheus keeps up to 24 hours locally with a 512 MB target. The example sets `metrics_block_minutes = 5` for a short verification run. The default is 30 minutes. Smaller blocks increase S3 requests. Allow extra time for block closure and upload. Verify the data before teardown.

Loki uses a single ingester copy per stream with a local write-ahead log. Unshipped data can be lost during abrupt termination. A prolonged outage can overflow the bounded log buffers. Each host evaluates alerts independently and duplicate notifications are possible.

Loki retention is 28 days. The encrypted private buckets expire objects after 30 days. The example `allow_teardown = true` permits Terraform to delete both buckets and their contents. Set it to false before deployment to protect nonempty buckets, and export required evidence before destroying a disposable stack.
