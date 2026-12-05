-- Allow trusted backend functions to insert OAuth states.

GRANT INSERT
ON TABLE public.pos_oauth_states
TO service_role;