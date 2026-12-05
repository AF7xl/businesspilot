
-- BusinessPilot Migration 015
-- Durable POS sales synchronization tracking
--
-- Creates:
--   pos_sync_runs
--   pos_sync_state
--
-- Does not modify existing sales data.
-- Backend-only write and read privileges.

BEGIN;

-- =============================================
-- 1. SYNC RUN HISTORY
-- =============================================

CREATE TABLE public.pos_sync_runs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    business_id UUID NOT NULL
        REFERENCES public.businesses(id)
        ON DELETE CASCADE,

    provider TEXT NOT NULL DEFAULT 'loyverse'
        CHECK (provider = 'loyverse'),

    resource TEXT NOT NULL DEFAULT 'receipts'
        CHECK (resource = 'receipts'),

    status TEXT NOT NULL DEFAULT 'running'
        CHECK (
            status IN (
                'running',
                'completed',
                'failed'
            )
        ),

    -- Fixed UTC update window being processed.
    window_start TIMESTAMPTZ NOT NULL,
    window_end TIMESTAMPTZ NOT NULL,

    pages_fetched INTEGER NOT NULL DEFAULT 0
        CHECK (pages_fetched >= 0),

    receipts_fetched INTEGER NOT NULL DEFAULT 0
        CHECK (receipts_fetched >= 0),

    receipts_saved INTEGER NOT NULL DEFAULT 0
        CHECK (receipts_saved >= 0),

    -- A safe application error identifier only.
    -- Never store access tokens or raw API errors.
    error_code TEXT,

    started_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    lease_expires_at TIMESTAMPTZ NOT NULL
        DEFAULT (now() + interval '5 minutes'),

    finished_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT pos_sync_runs_window_valid
        CHECK (window_end > window_start),

    CONSTRAINT pos_sync_runs_finished_valid
        CHECK (
            (status = 'running' AND finished_at IS NULL)
            OR
            (status IN ('completed', 'failed')
             AND finished_at IS NOT NULL)
        ),

    CONSTRAINT pos_sync_runs_business_id_unique
        UNIQUE (business_id, id)
);

-- Only one running receipts sync per business.
-- A stale running row must first be explicitly
-- marked failed by the future lease-recovery logic.

CREATE UNIQUE INDEX pos_sync_runs_one_running_idx
ON public.pos_sync_runs (
    business_id,
    provider,
    resource
)
WHERE status = 'running';

CREATE INDEX pos_sync_runs_history_idx
ON public.pos_sync_runs (
    business_id,
    started_at DESC
);

CREATE INDEX pos_sync_runs_stale_idx
ON public.pos_sync_runs (lease_expires_at)
WHERE status = 'running';

-- =============================================
-- 2. DURABLE SYNC CHECKPOINT
-- =============================================

CREATE TABLE public.pos_sync_state (
    business_id UUID NOT NULL
        REFERENCES public.businesses(id)
        ON DELETE CASCADE,

    provider TEXT NOT NULL DEFAULT 'loyverse'
        CHECK (provider = 'loyverse'),

    resource TEXT NOT NULL DEFAULT 'receipts'
        CHECK (resource = 'receipts'),

    -- NULL means no complete successful window.
    last_completed_window_end TIMESTAMPTZ,

    last_successful_run_id UUID,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    PRIMARY KEY (
        business_id,
        provider,
        resource
    ),

    CONSTRAINT pos_sync_state_run_fk
        FOREIGN KEY (
            business_id,
            last_successful_run_id
        )
        REFERENCES public.pos_sync_runs (
            business_id,
            id
        )
);

-- =============================================
-- 3. ROW LEVEL SECURITY
-- =============================================

ALTER TABLE public.pos_sync_runs
    ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.pos_sync_state
    ENABLE ROW LEVEL SECURITY;

-- No direct client policies yet.
-- A safe owner-scoped status RPC will be
-- added when the sync UI is implemented.

-- =============================================
-- 4. PERMISSIONS
-- =============================================

REVOKE ALL ON TABLE
    public.pos_sync_runs,
    public.pos_sync_state
FROM PUBLIC, anon, authenticated, service_role;

GRANT SELECT, INSERT, UPDATE, DELETE
ON TABLE
    public.pos_sync_runs,
    public.pos_sync_state
TO service_role;

COMMIT;
