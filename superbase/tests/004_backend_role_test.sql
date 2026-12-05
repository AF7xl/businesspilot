
-- BusinessPilot Step 9G-D6
-- Corrected backend-role verification.
-- Uses dummy tokens and rolls back all changes.

BEGIN;

DO $$
DECLARE
    v_business_id UUID;
    v_owner_id UUID;
    v_state_hash TEXT;
    v_access_token TEXT;
    v_refresh_token TEXT;
    v_connection_id UUID;
    v_count INTEGER;
BEGIN
    -- Find an existing business without
    -- a Loyverse connection.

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
            'No available test business found';
    END IF;

    -- Generate dummy test values.

    v_state_hash :=
        replace(gen_random_uuid()::TEXT, '-', '') ||
        replace(gen_random_uuid()::TEXT, '-', '');

    v_access_token :=
        'dummy_access_' || gen_random_uuid()::TEXT;

    v_refresh_token :=
        'dummy_refresh_' || gen_random_uuid()::TEXT;

    -- Create a temporary authorization record.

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

    -- Switch database execution to service_role.

    EXECUTE 'SET LOCAL ROLE service_role';

    -- Call the real backend finalization function.

    SELECT public.finalize_loyverse_connection(
        v_state_hash,
        v_access_token,
        v_refresh_token,
        3600
    )
    INTO v_connection_id;

    IF v_connection_id IS NULL THEN
        RAISE EXCEPTION
            'Backend finalization returned no ID';
    END IF;

    -- Confirm the connection was created.

    SELECT count(*)
    INTO v_count
    FROM public.pos_connections
    WHERE id = v_connection_id
      AND status = 'connected'
      AND access_token_secret_id IS NOT NULL
      AND refresh_token_secret_id IS NOT NULL;

    IF v_count <> 1 THEN
        RAISE EXCEPTION
            'Connection verification failed';
    END IF;

    RAISE NOTICE
        'PASS: service_role finalized dummy connection';

    -- Restore the administrator role.
    EXECUTE 'RESET ROLE';
END;
$$;

-- Undo the test state, connection, and Vault secrets.
ROLLBACK;
