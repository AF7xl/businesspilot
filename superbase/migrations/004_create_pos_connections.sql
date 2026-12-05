
-- BusinessPilot Migration 004
-- Secure metadata storage for POS connections.
-- OAuth tokens will be stored separately in Vault.

BEGIN;

CREATE TABLE public.pos_connections (
    id UUID PRIMARY KEY
        DEFAULT gen_random_uuid(),

    business_id UUID NOT NULL
        REFERENCES public.businesses(id)
        ON DELETE CASCADE,

    provider TEXT NOT NULL
        CHECK (provider IN ('loyverse')),

    provider_account_id TEXT,

    -- References to encrypted Supabase Vault secrets.
    -- Tokens themselves are NOT stored here.
    access_token_secret_id UUID,
    refresh_token_secret_id UUID,

    token_expires_at TIMESTAMPTZ,

    status TEXT NOT NULL DEFAULT 'pending'
        CHECK (
            status IN (
                'pending',
                'connected',
                'error',
                'disconnected'
            )
        ),

    connected_at TIMESTAMPTZ,
    last_synced_at TIMESTAMPTZ,

    created_at TIMESTAMPTZ NOT NULL
        DEFAULT now(),

    updated_at TIMESTAMPTZ NOT NULL
        DEFAULT now(),

    CONSTRAINT connected_requires_token
        CHECK (
            status <> 'connected'
            OR access_token_secret_id IS NOT NULL
        ),

    CONSTRAINT one_provider_per_business
        UNIQUE (business_id, provider)
);

CREATE INDEX idx_pos_connections_business
ON public.pos_connections (business_id);

-- Activate Row Level Security.
ALTER TABLE public.pos_connections
ENABLE ROW LEVEL SECURITY;

-- Do not grant browser or mobile users access.
REVOKE ALL ON public.pos_connections
FROM PUBLIC, anon, authenticated;

-- Only trusted backend functions may manage records.
GRANT SELECT, INSERT, UPDATE, DELETE
ON public.pos_connections
TO service_role;

COMMIT;
