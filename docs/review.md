# Desktop review

## Scaling review

Terraform validation and six mock plans passed, including the optional HA configuration. The SQLite exercise started a second worker before killing the first and advanced the lease manually. Eight duplicate requests produced one job and one final charge. This does not measure live AWS recovery time.

## Checks run on this checkout

- `python -m pytest -q`: 7 passed.
- `python security.py`: passed against an isolated SQLite database through FastAPI TestClient; the sanitized result is in `evidence/security-after.json`.
- `python recovery.py`: passed concurrent idempotent submission, owner isolation, worker kill, lease retry, completion and one-charge replay against isolated SQLite; result is in `evidence/recovery.json`.
- `python capture.py`: passed login, job running, job completion/charge, worker-offline alert and worker recovery against the local SQLite lab. Refreshed screenshots and network summary are in `evidence/`.
- `python -m compileall -q .`: passed.
- Docker Compose build/smoke could not run: Docker Desktop Linux engine was unavailable (`dockerDesktopLinuxEngine` pipe missing).
- k6 comparison could not run: `k6` is not installed.

## Still open before submission

1. Start Docker Desktop in Linux-container mode, then build and run Compose and the smoke check on a fresh database volume.
2. Run recovery, tenant isolation and permission tests against PostgreSQL. Local SQLite evidence does not validate PostgreSQL transactions, RLS or RDS behavior.
3. Run k6 profiles and preserve their raw output with runner details. The existing HTTPX burst is preliminary and is not a k6 result.
4. Run the hosted GitHub workflow and Jenkins pipeline. Configuration files alone are not evidence of a successful CI run.
5. Review the Cloudflare rules on an authorized domain. No live WAF or AWS alert was tested.
6. Treat the postmortem as a draft until an independent reviewer checks its timeline, impact, cause and corrective actions. Do not describe this simulation as a real production incident.
7. Review Terraform plans, costs, and the RDS migration on AWS before describing deployment as complete. No AWS resources were created.

The local browser screenshots show the SQLite lab only. Keep that scope visible when presenting them. Record personally repeated checks separately in `docs/AI-use.md`; the table there is intentionally blank.
