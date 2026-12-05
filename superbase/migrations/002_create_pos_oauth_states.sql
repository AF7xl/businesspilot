
-- BusinessPilot: Loyverse OAuth authorization states
-- Each state belongs to one user and one business.
-- Only trusted backend functions may access these records.

CREATE TABLE public.pos_oauth_states (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    business_id UUID NOT NULL
        REFERENCES public.businesses(id)
        ON DELETE CASCADE,

    initiated_by UUID NOT NULL
        REFERENCES auth.users(id)
        ON DELETE CASCADE,

    provider TEXT NOT NULL
        CHECK (provider IN ('loyverse')),

    state_hash TEXT NOT NULL UNIQUE
        CHECK (state_hash ~ '^[a-f0-9]{64}$'),

    created_at TIMESTAMPTZ NOT NULL
        DEFAULT now(),

    expires_at TIMESTAMPTZ NOT NULL
        DEFAULT (now() + INTERVAL '10 minutes'),

    used_at TIMESTAMPTZ,

    CONSTRAINT valid_state_expiry CHECK (
        expires_at > created_at
    )
);

CREATE INDEX idx_pos_oauth_states_expiry
ON public.pos_oauth_states (expires_at);

CREATE INDEX idx_pos_oauth_states_business
ON public.pos_oauth_states (business_id);

-- Enable Row Level Security.
ALTER TABLE public.pos_oauth_states
ENABLE ROW LEVEL SECURITY;

-- No browser/mobile client can directly read,
-- create, change or delete OAuth state records.
REVOKE ALL ON public.pos_oauth_states
FROM PUBLIC, anon, authenticated;

-- Only trusted backend code using a privileged
-- Supabase database role will manage the records.
