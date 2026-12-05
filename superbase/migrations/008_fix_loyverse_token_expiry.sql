
-- BusinessPilot Migration 008
-- Accept validated Loyverse token lifetimes up to 31 days.
-- Previous ceiling: 604800 seconds (7 days)
-- New ceiling: 2678400 seconds (31 days)

BEGIN;

CREATE OR REPLACE FUNCTION public.finalize_loyverse_connection(
    p_state_hash TEXT,
    p_access_token TEXT,
    p_refresh_token TEXT,
    p_expires_in INTEGER
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_business_id UUID;
    v_initiated_by UUID;

    v_access_secret_id UUID;
    v_refresh_secret_id UUID;

    v_connection_id UUID;
BEGIN

    -- Validate OAuth parameters.
    -- Tokens must never appear in error messages.

    IF p_state_hash IS NULL
       OR p_state_hash !~ '^[a-f0-9]{64}$'
       OR p_access_token IS NULL
       OR length(p_access_token) = 0
       OR p_expires_in IS NULL
       OR p_expires_in <= 0
       OR p_expires_in > 2678400 THEN

        RAISE EXCEPTION
            'Invalid OAuth connection parameters';

    END IF;

    -- Consume state atomically.
    -- Reject expired, missing or previously used states.

    UPDATE public.pos_oauth_states AS s
    SET used_at = now()
    WHERE s.state_hash = p_state_hash
      AND s.provider = 'loyverse'
      AND s.used_at IS NULL
      AND s.expires_at > now()
    RETURNING s.business_id, s.initiated_by
    INTO v_business_id, v_initiated_by;

    IF v_business_id IS NULL THEN
        RAISE EXCEPTION
            'Invalid, expired or already used OAuth state';
    END IF;

    -- Confirm that the initiating user still
    -- owns the associated business.

    IF NOT EXISTS (
        SELECT 1
        FROM public.businesses AS b
        WHERE b.id = v_business_id
          AND b.owner_id = v_initiated_by
    ) THEN

        RAISE EXCEPTION
            'Business authorization is no longer valid';

    END IF;

    -- Do not overwrite existing Loyverse connections.
    -- A separate reconnection flow will be added later.

    IF EXISTS (
        SELECT 1
        FROM public.pos_connections AS pc
        WHERE pc.business_id = v_business_id
          AND pc.provider = 'loyverse'
    ) THEN

        RAISE EXCEPTION
            'Loyverse connection already exists';

    END IF;

    -- Encrypt access token in Supabase Vault.

    v_access_secret_id :=
        vault.create_secret(p_access_token);

    -- Encrypt refresh token when provided.

    IF p_refresh_token IS NOT NULL
       AND length(p_refresh_token) > 0 THEN

        v_refresh_secret_id :=
            vault.create_secret(p_refresh_token);

    END IF;

    -- Store only Vault references and metadata.

    INSERT INTO public.pos_connections (
        business_id,
        provider,
        access_token_secret_id,
        refresh_token_secret_id,
        token_expires_at,
        status,
        connected_at
    )
    VALUES (
        v_business_id,
        'loyverse',
        v_access_secret_id,
        v_refresh_secret_id,
        now() + make_interval(secs => p_expires_in),
        'connected',
        now()
    )
    RETURNING id INTO v_connection_id;

    RETURN v_connection_id;

END;
$$;

-- Preserve backend-only execution permissions.

REVOKE ALL ON FUNCTION
public.finalize_loyverse_connection(
    TEXT, TEXT, TEXT, INTEGER
)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
public.finalize_loyverse_connection(
    TEXT, TEXT, TEXT, INTEGER
)
TO service_role;

COMMIT;
