-- BusinessPilot Migration 032
-- Fix permission needed for SELECT ... FOR UPDATE OF businesses in Migration 031.
-- Run in BusinessPilot-Staging FIRST; apply to the original project only after testing.
-- Narrow column UPDATE privilege is sufficient for PostgreSQL row locking.
-- Does not update any businesses or financial records.
BEGIN;

DO $check$
BEGIN
  IF to_regclass('public.businesses') IS NULL THEN
    RAISE EXCEPTION 'Missing public.businesses; apply earlier migrations';
  END IF;
  IF to_regprocedure('public.decide_business_sales_transaction(uuid,uuid,uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION 'Missing reconciliation function; apply Migration 031';
  END IF;
END
$check$;

GRANT UPDATE (id) ON TABLE public.businesses TO service_role;

DO $verify$
BEGIN
  IF NOT has_column_privilege('service_role', 'public.businesses', 'id', 'UPDATE') THEN
    RAISE EXCEPTION 'Service role lacks the required row-lock UPDATE privilege';
  END IF;
  IF has_table_privilege('authenticated', 'public.business_sales_review_events', 'INSERT') THEN
    RAISE EXCEPTION 'Unexpected authenticated access to financial review events';
  END IF;
END
$verify$;

COMMIT;
