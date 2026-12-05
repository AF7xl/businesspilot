-- BusinessPilot 11F-C | Migration 027
-- Register existing Loyverse connections as canonical data sources.
-- No sales written, no currency inferred, no credentials accessed.
-- Safety: refuse registration when a business has multiple Loyverse connections,
-- or when Loyverse receipts exist without exactly one corresponding connection.
BEGIN;

DO $guard$
DECLARE
  v_problem text;
BEGIN
  -- A provider-only pos_sales row cannot be mapped to a specific source
  -- when multiple connections for that provider share the business.
  SELECT string_agg(business_id::text || ' (' || connection_count || ' connections)', ', ')
    INTO v_problem
  FROM (
    SELECT business_id, count(*) AS connection_count
    FROM public.pos_connections
    WHERE provider = 'loyverse'
    GROUP BY business_id
    HAVING count(*) > 1
  ) q;
  IF v_problem IS NOT NULL THEN
    RAISE EXCEPTION 'Loyverse source registration blocked: ambiguous connections: %', v_problem;
  END IF;

  SELECT string_agg(s.business_id::text, ', ')
    INTO v_problem
  FROM (
    SELECT DISTINCT business_id
    FROM public.pos_sales
    WHERE provider = 'loyverse'
  ) s
  WHERE NOT EXISTS (
    SELECT 1 FROM public.pos_connections c
    WHERE c.business_id = s.business_id
      AND c.provider = 'loyverse'
  );
  IF v_problem IS NOT NULL THEN
    RAISE EXCEPTION 'Loyverse source registration blocked: receipts with no matching connection in businesses: %', v_problem;
  END IF;
END;
$guard$;

INSERT INTO public.business_data_sources (
  business_id, source_key, source_kind, provider, display_name, status
)
SELECT
  c.business_id,
  'loyverse:connection:' || c.id::text,
  'pos_api',
  'loyverse',
  'Loyverse POS',
  'active'
FROM public.pos_connections c
WHERE c.provider = 'loyverse'
ON CONFLICT (business_id, source_key) DO NOTHING;

-- Existing matching keys must not have been reused for a different provider/kind.
DO $verify$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM public.pos_connections c
    JOIN public.business_data_sources s
      ON s.business_id = c.business_id
     AND s.source_key = 'loyverse:connection:' || c.id::text
    WHERE c.provider = 'loyverse'
      AND (s.source_kind <> 'pos_api' OR s.provider IS DISTINCT FROM 'loyverse')
  ) THEN
    RAISE EXCEPTION 'Loyverse source key collision with incompatible source registration';
  END IF;
END;
$verify$;

COMMIT;
