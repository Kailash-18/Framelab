# Operations

## Start on a laptop

Use Python 3.14 in a fresh virtual environment. From the repository root on Windows:

```powershell
py -3.14 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements-test.txt
.\.venv\Scripts\python.exe local.py
```

Open http://127.0.0.1:8000. The launcher creates .env only if absent. Keep the file private. Choose Kailash (`LUNA_PASSWORD`) or Kishore (`RIVER_PASSWORD`). Open Operations (`OPS_PASSWORD`) in a separate tab. The internal account IDs remain `luna`, `river` and `ops` to preserve existing jobs. Each user starts with three fictional credits. Ctrl+C stops the processes. The direct launcher skips Nginx and stores studio.db in the working directory.

## Compose

Use Linux containers and Compose v2. If you skipped the launcher, run python bootstrap.py once. Run it again after upgrades to append missing keys without rotating existing credentials. Use generated hexadecimal values. The example file documents names only.

```sh
docker compose config --quiet
docker compose build api
docker compose up -d --no-build --wait --wait-timeout 120
docker compose ps
docker compose logs --tail 80 api worker edge
```

Visit http://127.0.0.1:8080. Only Nginx has a published port. The worker connects to PostgreSQL over the ledger network and publishes no ports. A named local volume carries the queue, ledger and heartbeat. The direct launcher and Compose use different databases. Never mount SQLite over a network filesystem or run it across hosts.

SLOTS defaults to 8. PORT defaults to 8080 for Compose. BIND_IP stays on loopback except behind the private host security group. Use a single API process because request limits and counters live in memory. Do not paste docker compose config output or inspect dumps into evidence.

## Deploy and roll back

On a reviewed Linux checkout use bash scripts/release.sh after the release checks pass. It tags the API and worker image with the short commit, waits for health and checks the served frontend configuration. The last healthy tag is stored in .last-release. On failure the script attempts to restore the previous app image. The first release has no fallback. Expect downtime. The script assumes default local port settings unless exported in the shell.

For a bad edge or Compose change, restore the reviewed config from the previous Git tag and recreate the stack. For a database change, pause writes, use pg_dump for Compose PostgreSQL, an RDS snapshot for AWS or the SQLite backup API for the direct lab and test restore before migrating. Restore data only after reconciling charges made since the backup. Never use volume deletion as a rollback. Stop with docker compose down. Preserve evidence separately.

## Alerts and triage

Every five seconds the API checks its actual frontend config and the database. The ops screen refreshes every three seconds. Look for firing and resolved JSON events. There is no external paging integration. Successful health, metrics and dashboard polls are excluded from traffic counts.

| Signal | Condition | First action |
|---|---|---|
| Target invalid | Parsed base differs from /api or config unreadable | Check the served asset and roll back the frontend |
| Worker offline | Pulse absent or older than 15 s | Check logs and volume access, then restart worker |
| Backlog | Over 20 waiting | Check slots, heartbeat and disk pressure |
| Failed jobs | Over 5% of all terminal jobs | Group failed job IDs by attempt and release |
| API errors | At least 3 HTTP 5xx in 60 s | Trace request IDs to deployment |
| Access denied | At least 5 HTTP 401/403 in 60 s | Review route, account activity and role changes |
| Rate limit | At least 3 app HTTP 429 in 60 s | Check source distribution and tighten the edge rule |

The target check catches the assignment's specific bad config within one healthy evaluation cycle. It cannot observe a stale CDN response, an unavailable API or JavaScript that ignores the config. The browser acceptance test checks the actual click path. A separate external synthetic check is still needed for continuous end-to-end coverage.

## Incident response

1. Triage. Assign a lead, note UTC and IST, estimate affected jobs, classify availability, confidentiality and billing impact.
2. Contain. Pause generation or restrict the affected route. Revoke compromised sessions by rotating the signing key and restarting the API when needed. Keep job status readable.
3. Preserve. Export redacted request and worker logs, release digest, rule IDs, timestamps and a consistent database backup. Restrict access and record hashes and custody.
4. Remediate. Roll back the bad release or remove excessive permissions. Reproduce with synthetic accounts, then apply a regression test.
5. Recover. Verify a successful generation, one charge, a denied cross-account read, normal error rates and a draining queue. Reconcile holds and refunds before closing.
6. Communicate. Send the incident lead verified scope and the next update time. Give affected users a clear recovery and credit timeline. Record owners and follow-up dates.

## CI policy

GitHub Actions checks pull requests and pushes to main. Require the release job in branch protection after publishing. The workflow cannot configure branch protection itself. It has read-only repository access and no AWS credentials.

Blocking checks include a secret finding, a known Python dependency vulnerability, medium-or-higher Bandit findings with at least medium confidence, high or critical image findings, failed tests, invalid Terraform, unsuccessful Compose startup or a k6 threshold failure. Scanner outages fail closed. Low and medium application image findings are reported for review without blocking release. Missing optional evidence uploads generate warnings. Separate CycloneDX inventories cover both the app and edge images. No deployment runs automatically.
## Reviewing a release

The main workflow calls infrastructure.yml and images.yml. The release job evaluates every required result, including skipped and cancelled jobs. Pull requests only verify images. A successful main push or manual main run also produces a candidate archive and checksum. No workflow has an AWS trust token or permission to deploy.

1. Review the selected commit and the release job. Check the image IDs, vulnerability reports, SBOMs, browser evidence and k6 profiles for the same run.
2. The runner builds one application image. The API and worker share its ID. The edge has its own ID. CI checks all three running containers before smoke testing. Packaging fails if either tag moved.
3. Download the candidate and verify the checksum. Verify its origin against the trusted workflow run independently. A checksum alone is not a signature. The candidate expires after three days. Evidence expires after seven.
4. For local Compose keep the defaults. The ci override disables restarts to expose crashes. The aws override requires preloaded images and the mounted data disk. The release script is for a separate local build and does not promote the CI artifact.

Resource limits in .env.example are initial ceilings. Check the memory and CPU available on the actual host. A healthy Docker probe reports state, and an exited process can restart under the normal profile. An unhealthy but still running process requires operator action.
