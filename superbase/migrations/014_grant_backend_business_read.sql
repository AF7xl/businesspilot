-- BusinessPilot Migration 014
-- Allow backend services to verify business existence.

GRANT SELECT
ON TABLE public.businesses
TO service_role;