# Security assessment

All accounts, content and incidents are fictional. Testing is confined to a temporary local instance of this repository. No third-party target is accepted by the test scripts.

## What an automated browser can see

An anonymous browser can download the HTML, CSS, JavaScript and public API base. It can see route names, the three account names (Kailash, Kishore and Operations), credit display logic and the advertised simulation time. A signed-in user can read their balance, three synthetic examples and the state and attempt count of a job they own. The operator receives aggregate counts and alert messages. No video files, customer uploads, paid provider, model prompts or third-party inference credentials exist in this simulation.

A browser can copy anything it can render. Keep valuable decisions on the server. Never rely on minification, a hidden button or a random job ID for authorization. A public assignment repository exposes its own source by design. Keep real proprietary code and production material outside it.

## Surface and control map

| Asset and boundary | Threat | Control | Evidence |
|---|---|---|---|
| Loopback / and /assets | Accidental disclosure | Four allowlisted assets, no source maps, same-origin CSP | security-before.json and capture.py |
| POST /api/login | Repeated guesses | Generated per-user secrets, timing-safe comparison and throttling | access.py and edge/nginx.conf |
| POST /api/generate | Duplicate spend | JWT, per-owner key, serialized reservation | recovery.json |
| GET /api/jobs/{id} and /api/me | Cross-account read | Signed subject, scoped SQL view and balance query | Owner 200, second user 404 |
| GET /api/examples | Bulk collection | Fixed small response, burst ticket and hard cap | 5 accepted, 10 limited |
| GET /api/ops and /metrics | Privileged data leak | Operator dependency, edge denies metrics | F01 and F02 below |
| SQLite volume | Unrestricted process access | Local SQLite read policy. Compose uses an private PostgreSQL network | test_scope pending |
| AWS origin and release bucket | Direct access and tampering | SG allowlists, scoped GET, verified digest | Terraform and boot template, unverified |
| GitHub Actions and images | Credentials or vulnerable packages | Read-only jobs, Gitleaks, pip-audit, Bandit and Trivy | Workflow pending |

## Findings register

| ID and severity | Asset and impact | Baseline evidence | Fix or recommendation | Owner | Retest |
|---|---|---|---|---|---|
| F01 Medium | Metrics exposed workload and timing | Anonymous GET /metrics returned 200 | Require operator and block edge access | API | **Verified (2026-12-31):** `public_metrics: 401` in `evidence/security-after.json` (edge blocks with `404`) |
| F02 High | Operator abuse could go unnoticed | Five denied requests returned 403, alert false | Count denied monitoring requests in security window | Operations | **Verified (2026-12-31):** `denied_ops: [403,403,403,403,403]`, `auth_alert: true` in `evidence/security-after.json` |
| F03 Medium | One compromised host can access the ledger | API and worker share local volume | Separate DB roles and external audit logs before production | Platform | Open |
| F04 Medium | Distributed bots can rotate identities | Per-process counters, user-agent heuristics | Managed challenge and shared limits across replicas | Security | Cloud verification pending |
| F05 Low | Simulated catalog can be copied slowly | Five rapid reads allowed | Keep catalog public-safe, meter any private exports | Product | Accepted for public examples |

## Method and retest

The original baseline at commit dbc0cab used FastAPI TestClient. It checked the public resources for the current runtime secrets and loopback addresses, exercised login, roles, object ownership and bounded page/API bursts. Of 35 additional page reads, 29 succeeded and six received 429 because the resource inspection had already consumed one page request. The catalog returned 429 on ten of 15 requests. The rate alert fired. The anonymous balance check returned 401. The database file, .env, map, private source path and synthetic file path returned 404. These are application-level checks. The proxy and Cloudflare were absent.

Run python security.py on the final revision. Compare evidence/security-before.json with evidence/security-after.json and run python -m pytest -q. Confirm both fixes in raw output before changing their status. On a fresh Compose stack run python smoke.py to check the actual edge. Capture the browser network inventory with python capture.py. Review response bodies in a clean profile, especially config, script and job status. Do not publish a HAR with cookies, credentials or Authorization headers.

SQLite has no database users, grants or native PostgreSQL RLS. Supabase is absent. The read-only status connection permits base reads through a temporary owner view. A separate test rejects direct table reads and writes under that policy. Write connections and the worker remain trusted. Local files are outside the served folder. There is no public object download endpoint. The optional S3 bucket only stores release artifacts and requires its own live policy review.

## Alert response

Repeated 401/403 events or bursts of 429s warrant investigation. Correlate request IDs with route and time. Inspect proxy logs independently because requests stopped at the edge do not reach application counters. Temporarily reduce limits for abusive traffic while preserving status reads. See operations.md for evidence handling and recovery.

