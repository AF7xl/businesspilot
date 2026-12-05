
-- BusinessPilot Migration 009
-- Secure access to an existing Loyverse token.
-- Only trusted backend code may execute this function.

BEGIN;

CREATE FUNCTION public.get_loyverse_access_token(
    p_business_id UUID
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_token TEXT;
BEGIN
    -- Reject missing business identifiers.

    IF p_business_id IS NULL THEN
        RAISE EXCEPTION
            'Business ID is required';
    END IF;

    -- Only retrieve tokens for connected accounts.
    -- Reject expired tokens with a 60-second buffer.
    -- Do not return token information in errors.

    SELECT vs.decrypted_secret
    INTO v_token
    FROM public.pos_connections AS pc
    JOIN vault.decrypted_secrets AS vs
        ON vs.id = pc.access_token_secret_id
    WHERE pc.business_id = p_business_id
      AND pc.provider = 'loyverse'
      AND pc.status = 'connected'
      AND pc.token_expires_at >
          now() + interval '60 seconds';

    IF v_token IS NULL OR length(v_token) = 0 THEN
        RAISE EXCEPTION
            'No valid Loyverse access token available';
    END IF;

    RETURN v_token;
END;
$$;

-- Never expose this function to application users.

REVOKE ALL ON FUNCTION
public.get_loyverse_access_token(UUID)
FROM PUBLIC, anon, authenticated;

-- Allow only the trusted backend role.

GRANT EXECUTE ON FUNCTION
public.get_loyverse_access_token(UUID)
TO service_role;

COMMIT;
