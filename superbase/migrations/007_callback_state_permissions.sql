
-- BusinessPilot Migration 007
-- Allow trusted callback backend to validate OAuth state.
-- No direct client access is permitted.

BEGIN;

GRANT SELECT
ON TABLE public.pos_oauth_states
TO service_role;

-- Keep browser and mobile clients blocked.
REVOKE ALL ON public.pos_oauth_states
FROM PUBLIC, anon, authenticated;

COMMIT;
