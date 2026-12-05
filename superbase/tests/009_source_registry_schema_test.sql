-- BusinessPilot Test 009: safe read-only catalog checks for Migration 018.
-- This test does not create or modify any tenant data.
-- Run in Supabase SQL Editor as postgres after Migration 018.
DO $test$
DECLARE
  v_oid oid;
  v_rls boolean;
  v_check_count integer;
BEGIN
  SELECT c.oid, c.relrowsecurity INTO v_oid, v_rls
  FROM pg_catalog.pg_class c
  JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public' AND c.relname = 'business_data_sources'
    AND c.relkind = 'r';
  IF v_oid IS NULL THEN
    RAISE EXCEPTION 'FAIL: source registry table missing';
  END IF;
  IF v_rls IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'FAIL: source registry RLS not enabled';
  END IF;

  IF has_table_privilege('anon', v_oid, 'SELECT')
     OR has_table_privilege('authenticated', v_oid, 'SELECT')
     OR has_table_privilege('authenticated', v_oid, 'INSERT')
     OR has_table_privilege('authenticated', v_oid, 'UPDATE')
     OR has_table_privilege('authenticated', v_oid, 'DELETE') THEN
    RAISE EXCEPTION 'FAIL: source registry exposed to public clients';
  END IF;
  IF NOT (has_table_privilege('service_role', v_oid, 'SELECT')
     AND has_table_privilege('service_role', v_oid, 'INSERT')
     AND has_table_privilege('service_role', v_oid, 'UPDATE')
     AND has_table_privilege('service_role', v_oid, 'DELETE')) THEN
    RAISE EXCEPTION 'FAIL: backend permissions incomplete';
  END IF;

  SELECT count(*) INTO v_check_count
  FROM pg_catalog.pg_constraint
  WHERE conrelid = v_oid AND contype = 'f'
    AND pg_catalog.pg_get_constraintdef(oid) LIKE '%businesses%';
  IF v_check_count <> 1 THEN
    RAISE EXCEPTION 'FAIL: required businesses foreign key missing';
  END IF;

  SELECT count(*) INTO v_check_count
  FROM pg_catalog.pg_constraint
  WHERE conrelid = v_oid AND contype = 'u'
    AND pg_catalog.pg_get_constraintdef(oid) LIKE '%business_id, source_key%';
  IF v_check_count <> 1 THEN
    RAISE EXCEPTION 'FAIL: per-business idempotency constraint missing';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_attribute
    WHERE attrelid = v_oid AND attname = 'source_kind' AND NOT attisdropped
  ) THEN
    RAISE EXCEPTION 'FAIL: source kind missing';
  END IF;
END;
$test$;

-- Optional human-readable verification: expect all booleans as shown.
SELECT
  c.relrowsecurity AS rls_enabled,
  has_table_privilege('authenticated', c.oid, 'SELECT') AS client_can_read,
  has_table_privilege('authenticated', c.oid, 'INSERT') AS client_can_insert,
  has_table_privilege('service_role', c.oid, 'SELECT') AS backend_can_read,
  has_table_privilege('service_role', c.oid, 'INSERT') AS backend_can_insert
FROM pg_catalog.pg_class c
JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'public' AND c.relname = 'business_data_sources';
