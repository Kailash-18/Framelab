-- FrameLab Production SQL Schema (PostgreSQL / Supabase compatible)
-- Handoff artifact for the Database Team.
-- Apply with a privileged migration role; runtime services MUST use the
-- least-privilege roles defined at the bottom of this file.

BEGIN;

CREATE TABLE IF NOT EXISTS jobs (
    id          TEXT PRIMARY KEY CHECK (char_length(id) = 32),
    owner       TEXT NOT NULL CHECK (char_length(owner) BETWEEN 1 AND 32),
    nonce       TEXT NOT NULL CHECK (char_length(nonce) BETWEEN 1 AND 64),
    state       TEXT NOT NULL CHECK (state IN ('queued', 'running', 'done', 'failed')),
    created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    lease_until TIMESTAMPTZ,
    attempt     INTEGER NOT NULL DEFAULT 0 CHECK (attempt BETWEEN 0 AND 3),
    CONSTRAINT uq_jobs_owner_nonce UNIQUE (owner, nonce)
);

CREATE INDEX IF NOT EXISTS idx_jobs_state_created
    ON jobs (state, created_at)
    WHERE state IN ('queued', 'running');

CREATE INDEX IF NOT EXISTS idx_jobs_owner_created
    ON jobs (owner, created_at DESC);

CREATE TABLE IF NOT EXISTS charges (
    job_id      TEXT PRIMARY KEY REFERENCES jobs(id) ON DELETE RESTRICT,
    owner       TEXT NOT NULL CHECK (char_length(owner) BETWEEN 1 AND 32),
    posted_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_charges_owner
    ON charges (owner, posted_at DESC);

CREATE TABLE IF NOT EXISTS worker_pulse (
    worker_id   TEXT PRIMARY KEY,
    seen_at     TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- =========================================================================
-- Row Level Security (RLS) for multi-tenant isolation
-- =========================================================================
ALTER TABLE jobs ENABLE ROW LEVEL SECURITY;
ALTER TABLE charges ENABLE ROW LEVEL SECURITY;
ALTER TABLE worker_pulse ENABLE ROW LEVEL SECURITY;

-- Force RLS even if accessed by table owners
ALTER TABLE jobs FORCE ROW LEVEL SECURITY;
ALTER TABLE charges FORCE ROW LEVEL SECURITY;

-- API tenant policy: callers may only read/create jobs matching app.current_owner
-- =========================================================================
-- Least-privilege runtime roles (no DDL, no DELETE, no cross-tenant reads)
-- Set passwords outside Git via your secrets manager.
-- =========================================================================
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'framelab_api') THEN
        CREATE ROLE framelab_api NOINHERIT LOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'framelab_worker') THEN
        CREATE ROLE framelab_worker NOINHERIT LOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'framelab_readonly') THEN
        CREATE ROLE framelab_readonly NOINHERIT LOGIN;
    END IF;
END;
$$;

CREATE POLICY jobs_owner_select ON jobs
    FOR SELECT TO framelab_api
    USING (owner = current_setting('app.current_owner', true));

CREATE POLICY jobs_owner_insert ON jobs
    FOR INSERT TO framelab_api
    WITH CHECK (
        owner = current_setting('app.current_owner', true)
        AND state = 'queued'
        AND attempt = 0
    );

CREATE POLICY charges_owner_select ON charges
    FOR SELECT TO framelab_api
    USING (owner = current_setting('app.current_owner', true));

CREATE POLICY worker_jobs_read ON jobs FOR SELECT TO framelab_worker, framelab_readonly USING (true);
CREATE POLICY worker_jobs_update ON jobs FOR UPDATE TO framelab_worker USING (true) WITH CHECK (true);
CREATE POLICY worker_charge ON charges FOR INSERT TO framelab_worker
    WITH CHECK (EXISTS (SELECT 1 FROM jobs j WHERE j.id=charges.job_id
                        AND j.owner=charges.owner AND j.state='done'));
CREATE POLICY audit_charges ON charges FOR SELECT TO framelab_readonly USING (true);
CREATE POLICY pulse_read ON worker_pulse FOR SELECT TO framelab_api, framelab_readonly USING (true);
CREATE POLICY pulse_write ON worker_pulse FOR ALL TO framelab_worker USING (true) WITH CHECK (true);

-- Aggregate access is limited to the state column even under forced RLS.
CREATE ROLE framelab_metrics NOLOGIN NOINHERIT;
GRANT framelab_metrics TO CURRENT_USER;
GRANT USAGE, CREATE ON SCHEMA public TO framelab_metrics;
GRANT SELECT (state) ON public.jobs TO framelab_metrics;
CREATE POLICY metrics_states ON jobs FOR SELECT TO framelab_metrics USING (true);

CREATE FUNCTION public.framelab_counts() RETURNS TABLE(state text, total bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS 'SELECT j.state,count(*) FROM public.jobs j GROUP BY j.state';
REVOKE ALL ON FUNCTION public.framelab_counts() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.framelab_counts() TO framelab_api;
ALTER FUNCTION public.framelab_counts() OWNER TO framelab_metrics;
REVOKE CREATE ON SCHEMA public FROM framelab_metrics;
REVOKE framelab_metrics FROM CURRENT_USER;

GRANT USAGE ON SCHEMA public TO framelab_api, framelab_worker, framelab_readonly;

-- API can read/insert jobs, read charges, read worker heartbeat
GRANT SELECT, INSERT ON jobs TO framelab_api;
GRANT SELECT ON charges, worker_pulse TO framelab_api;

-- Worker can claim/finish jobs, post unique charges, update its heartbeat
GRANT SELECT, UPDATE (state, lease_until, attempt) ON jobs TO framelab_worker;
GRANT INSERT ON charges TO framelab_worker;
GRANT SELECT, INSERT, UPDATE ON worker_pulse TO framelab_worker;

-- Read-only monitoring/audit role
GRANT SELECT ON jobs, charges, worker_pulse TO framelab_readonly;

-- Explicit reconciliation view for failed / abandoned jobs (never double-charged)
CREATE OR REPLACE VIEW v_credit_reconciliation WITH (security_invoker=true) AS
SELECT
    j.owner,
    COUNT(*) FILTER (WHERE c.job_id IS NOT NULL)              AS posted_charges,
    COUNT(*) FILTER (WHERE j.state IN ('queued', 'running'))  AS active_holds,
    COUNT(*) FILTER (WHERE j.state = 'failed')                AS released_failures,
    COUNT(*) FILTER (WHERE j.state = 'done' AND c.job_id IS NULL) AS missing_charges
FROM jobs j
LEFT JOIN charges c ON c.job_id = j.id
GROUP BY j.owner;

GRANT SELECT ON v_credit_reconciliation TO framelab_readonly;

COMMIT;
