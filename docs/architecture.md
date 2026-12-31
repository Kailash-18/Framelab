# Architecture & Trust-Boundary Diagrams

Editable Mermaid source for both required visuals. High-resolution vector exports are saved in [diagrams/](diagrams/).

Compose runs PostgreSQL locally. AWS uses one private RDS PostgreSQL instance. Queue and ledger are tables in the same database.

## 1. System Architecture (Part A)

Vector export: [system-architecture.svg](diagrams/system-architecture.svg)

```mermaid
flowchart LR
    U["User / Browser<br/>Web App (JWT session)"]
    E["Edge Security<br/>Cloudflare WAF + Nginx<br/>Rate limits · TLS · Headers"]
    A["Application API<br/>FastAPI (non-root 10001)<br/>Auth · Validation · Idempotency"]
    R[("PostgreSQL jobs and credit holds")]
    W["Background Worker<br/>Separate container (SLOTS=8)<br/>30s sim · Lease fencing"]
    D[("SQL Database<br/>db/schema.sql (Postgres/RLS)<br/>Local fallback: SQLite WAL")]
    O["Observability<br/>Prometheus /metrics · /api/ops<br/>7 Alerts · JSON Logs"]
    C["CI/CD Security<br/>Gitleaks · pip-audit · Bandit<br/>Trivy + SBOM · Terraform · k6"]

    U -->|"HTTPS (GET/POST only)"| E
    E -->|"internal net :8000"| A
    A -->|"Transactional enqueue"| R
    W -->|"Claim / Heartbeat / Finish"| R
    A -.->|"Same database"| D
    W -.->|"Same database"| D
    A -->|"Metrics & JSON events"| O
    C -.->|"Verify & gate image"| A
```

## 2. Security Architecture & Trust Boundaries (Part B)

Vector export: [security-trust-boundaries.svg](diagrams/security-trust-boundaries.svg)

```mermaid
flowchart TB
    subgraph T0["Boundary 0 — Untrusted Internet"]
        USER["Browser / AI Agent / Scraper"]
    end

    subgraph T1["Boundary 1 — Public Edge (DMZ)"]
        CF["Cloudflare WAF (config)<br/>Bot challenge · Rate rules"]
        NG["Nginx Reverse Proxy (:8080)<br/>Blocks /metrics, traversal, 8k cap"]
    end

    subgraph T2["Boundary 2 — Private Internal Network"]
        API["FastAPI Service (read-only)<br/>JWT HS256 · CSP · Request-ID"]
        RD[("PostgreSQL roles and RLS")]
        WK["Worker Pool (read-only)<br/>No public port · UID 10001"]
    end

    subgraph T3["Boundary 3 — Data & Audit Layer"]
        DB[("PostgreSQL / RLS Schema<br/>framelab_api · framelab_worker · framelab_readonly")]
        OBS["Ops Monitor & Logs<br/>ops-only /api/ops · 401/403 & 429 alerts"]
    end

    USER -->|"HTTPS"| CF --> NG
    NG -->|"Allowlisted routes only"| API
    API -->|"Auth + Idempotency + Limits"| RD
    WK -->|"Lease-fenced claim/finish"| RD
    API -.->|"Least-privilege SELECT/INSERT"| DB
    WK -.->|"Scoped UPDATE + charge INSERT"| DB
    API -->|"Redacted JSON + metrics"| OBS
```

### Asset → Threat → Control → Evidence Map

| Asset | Threat | Control | Evidence |
| :--- | :--- | :--- | :--- |
| `/` & `/assets/*` | Secret / source leak | 4 allowlisted files, no source maps, strict CSP | `evidence/security-after.json` |
| `/api/login` | Brute force | Per-user CSPRNG secrets, `compare_digest`, 10/min limit | `access.py`, `edge/nginx.conf` |
| `/api/generate` | Double-charge / replay | Atomic `UNIQUE(owner, nonce)` and transaction | `test_studio.py`, `evidence/recovery.json` |
| `/api/jobs/{id}` | IDOR / cross-tenant read | Signed JWT owner check + SQL view/authorizer + RLS schema | `owner: 200`, `other: 404` |
| `/api/examples` | Automated scraping | Burst ticket challenge + per-process rate cap | `api_burst: 5x200 / 10x429` |
| `/metrics` & `/api/ops` | Telemetry leak / abuse | `ops`-only auth, Nginx `404`, repeated-403 alert | F01 (`401`) & F02 (`auth_alert: true`) |
| `studio.db` / `.env` | Direct file exfiltration | Stored outside web root, ignored by Git | `/studio.db: 404`, `/.env: 404` |
| Container & CI pipeline | Vulns / leaked secrets | `read_only`, `cap_drop: ALL`, Gitleaks, Bandit, Trivy | `.github/workflows/*.yml`, `Jenkinsfile` |
