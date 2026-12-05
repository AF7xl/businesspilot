
-- BusinessPilot Migration 005
-- Secure, single-use Loyverse OAuth state consumption

BEGIN;

CREATE FUNCTION public.consume_pos_oauth_state(
    p_state_hash TEXT
)
RETURNS TABLE (
    business_id UUID,
    initiated_by UUID
)
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
    UPDATE public.pos_oauth_states AS s
    SET used_at = now()
    WHERE s.state_hash = p_state_hash
      AND s.provider = 'loyverse'
      AND s.used_at IS NULL
      AND s.expires_at > now()
      AND s.expires_at > s.created_at
    RETURNING
        s.business_id,
        s.initiated_by;
$$;

-- Remove default function execution permissions.
REVOKE ALL ON FUNCTION
    public.consume_pos_oauth_state(TEXT)
FROM PUBLIC, anon, authenticated;

-- Only trusted backend operations can execute it.
GRANT EXECUTE ON FUNCTION
    public.consume_pos_oauth_state(TEXT)
TO service_role;

COMMIT;
