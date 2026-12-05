
-- BusinessPilot Step 9G-D2
-- Test OAuth finalization and Vault token storage.
-- Uses temporary dummy credentials only.
-- All changes are rolled back.

BEGIN;

DO $$
DECLARE
    v_business_id UUID;
    v_owner_id UUID;

    v_state_hash TEXT;
    v_access_token TEXT;
    v_refresh_token TEXT;

    v_connection_id UUID;
    v_access_secret_id UUID;
    v_refresh_secret_id UUID;

    v_access_valid BOOLEAN;
    v_refresh_valid BOOLEAN;
    v_connection_count INTEGER;

BEGIN
    -- Find a business without an existing
    -- Loyverse connection.

    SELECT b.id, b.owner_id
    INTO v_business_id, v_owner_id
    FROM public.businesses AS b
    WHERE NOT EXISTS (
        SELECT 1
        FROM public.pos_connections AS pc
        WHERE pc.business_id = b.id
          AND pc.provider = 'loyverse'
    )
    LIMIT 1;

    IF v_business_id IS NULL THEN
        RAISE EXCEPTION
            'No unconnected business available for test';
    END IF;

    -- Generate unique dummy values.

    v_state_hash =
        replace(gen_random_uuid()::TEXT, '-', '') ||
        replace(gen_random_uuid()::TEXT, '-', '');

    v_access_token =
        'test_access_' || gen_random_uuid()::TEXT;

    v_refresh_token =
        'test_refresh_' || gen_random_uuid()::TEXT;

    -- Create a temporary OAuth authorization state.

    INSERT INTO public.pos_oauth_states (
        business_id,
        initiated_by,
        provider,
        state_hash
    )
    VALUES (
        v_business_id,
        v_owner_id,
        'loyverse',
        v_state_hash
    );

    -- Complete the OAuth database transaction.

    SELECT public.finalize_loyverse_connection(
        v_state_hash,
        v_access_token,
        v_refresh_token,
        3600
    )
    INTO v_connection_id;

    IF v_connection_id IS NULL THEN
        RAISE EXCEPTION
            'Connection creation failed';
    END IF;

    -- Get the encrypted secret references.

    SELECT
        access_token_secret_id,
        refresh_token_secret_id
    INTO
        v_access_secret_id,
        v_refresh_secret_id
    FROM public.pos_connections
    WHERE id = v_connection_id
      AND status = 'connected';

    IF v_access_secret_id IS NULL
       OR v_refresh_secret_id IS NULL THEN
        RAISE EXCEPTION
            'Token references are missing';
    END IF;

    -- Verify that Vault can recover both
    -- original dummy token values.
    -- Do not print decrypted tokens.

    SELECT EXISTS (
        SELECT 1
        FROM vault.decrypted_secrets
        WHERE id = v_access_secret_id
          AND decrypted_secret = v_access_token
    )
    INTO v_access_valid;

    SELECT EXISTS (
        SELECT 1
        FROM vault.decrypted_secrets
        WHERE id = v_refresh_secret_id
          AND decrypted_secret = v_refresh_token
    )
    INTO v_refresh_valid;

    IF NOT v_access_valid OR NOT v_refresh_valid THEN
        RAISE EXCEPTION
            'Vault token verification failed';
    END IF;

    -- Verify exactly one connection was created.

    SELECT count(*)
    INTO v_connection_count
    FROM public.pos_connections
    WHERE id = v_connection_id
      AND status = 'connected';

    IF v_connection_count <> 1 THEN
        RAISE EXCEPTION
            'Connection record verification failed';
    END IF;

    RAISE NOTICE
        'PASS: Connection created, tokens verified in Vault.';

END;
$$;

-- Remove temporary connection, states and Vault secrets.
ROLLBACK;
