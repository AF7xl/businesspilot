
-- BusinessPilot Step 9G-C
-- OAuth single-use and expiration security tests
-- All test data will be rolled back.

BEGIN;

DO $$
DECLARE
    v_business_id UUID;
    v_user_id UUID;
    v_state_hash TEXT;
    v_expired_hash TEXT;
    v_first_count INTEGER;
    v_second_count INTEGER;
    v_expired_count INTEGER;
BEGIN
    -- Find an existing test business.
    SELECT id, owner_id
    INTO v_business_id, v_user_id
    FROM public.businesses
    ORDER BY created_at
    LIMIT 1;

    IF v_business_id IS NULL THEN
        RAISE EXCEPTION
            'No business available for testing';
    END IF;

    -- Generate a unique 64-character test hash.
    v_state_hash :=
        replace(gen_random_uuid()::TEXT, '-', '') ||
        replace(gen_random_uuid()::TEXT, '-', '');

    -- Insert one temporary valid authorization state.
    INSERT INTO public.pos_oauth_states (
        business_id,
        initiated_by,
        provider,
        state_hash
    )
    VALUES (
        v_business_id,
        v_user_id,
        'loyverse',
        v_state_hash
    );

    -- First consumption must succeed.
    SELECT count(*)
    INTO v_first_count
    FROM public.consume_pos_oauth_state(
        v_state_hash
    );

    -- Second consumption must fail.
    SELECT count(*)
    INTO v_second_count
    FROM public.consume_pos_oauth_state(
        v_state_hash
    );

    IF v_first_count <> 1
       OR v_second_count <> 0 THEN
        RAISE EXCEPTION
            'Single-use protection failed';
    END IF;

    -- Generate another unique state hash.
    v_expired_hash :=
        replace(gen_random_uuid()::TEXT, '-', '') ||
        replace(gen_random_uuid()::TEXT, '-', '');

    -- Insert a state that has already expired.
    INSERT INTO public.pos_oauth_states (
        business_id,
        initiated_by,
        provider,
        state_hash,
        created_at,
        expires_at
    )
    VALUES (
        v_business_id,
        v_user_id,
        'loyverse',
        v_expired_hash,
        now() - interval '20 minutes',
        now() - interval '10 minutes'
    );

    -- Expired state must be rejected.
    SELECT count(*)
    INTO v_expired_count
    FROM public.consume_pos_oauth_state(
        v_expired_hash
    );

    IF v_expired_count <> 0 THEN
        RAISE EXCEPTION
            'Expired-state protection failed';
    END IF;

    RAISE NOTICE
        'PASS: First request accepted, replay rejected, expired request rejected.';
END;
$$;

-- Remove every change made during the test.
ROLLBACK;
