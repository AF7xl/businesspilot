
-- BusinessPilot Migration 010
-- Secure, owner-scoped Loyverse connection status
-- No tokens or Vault identifiers are returned.

BEGIN;

CREATE OR REPLACE FUNCTION
public.get_loyverse_connection_status(
    p_business_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_result JSONB;
BEGIN
    -- Require an authenticated user.
    IF (SELECT auth.uid()) IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '42501';
    END IF;

    -- Reject missing business identifiers.
    IF p_business_id IS NULL THEN
        RAISE EXCEPTION 'Business ID is required'
            USING ERRCODE = '22023';
    END IF;

    -- The business ownership condition is mandatory.
    -- Only safe connection metadata is selected.
    -- A missing connection returns "not_connected".

    SELECT jsonb_build_object(
        'status',
            COALESCE(pc.status, 'not_connected'),
        'connected_at',
            pc.connected_at,
        'last_synced_at',
            pc.last_synced_at,
        'token_expires_at',
            pc.token_expires_at
    )
    INTO v_result
    FROM public.businesses AS b
    LEFT JOIN public.pos_connections AS pc
        ON pc.business_id = b.id
       AND pc.provider = 'loyverse'
    WHERE b.id = p_business_id
      AND b.owner_id = (SELECT auth.uid());

    -- Reject nonexistent businesses and
    -- businesses owned by another user.
    IF v_result IS NULL THEN
        RAISE EXCEPTION
            'Business not found or access denied'
            USING ERRCODE = '42501';
    END IF;

    RETURN v_result;
END;
$$;

-- Restrict access to signed-in users.
-- Internal ownership verification protects
-- every requested business_id.

REVOKE ALL ON FUNCTION
public.get_loyverse_connection_status(UUID)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
public.get_loyverse_connection_status(UUID)
TO authenticated;

COMMIT;
