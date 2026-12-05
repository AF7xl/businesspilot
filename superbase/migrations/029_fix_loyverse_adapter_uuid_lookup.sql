-- BusinessPilot Migration 029 / Step 11F-G UUID lookup fix
-- Controlled Loyverse receipt -> canonical transaction adapter.
-- Replaces the previous function definition ONLY; does not import anything.
-- Corrects PostgreSQL 42883: min(uuid) does not exist.
-- Execute flag defaults FALSE. Financial reporting remains pending_review.
-- Requires migration 027 and canonical transaction schema from migration 020.
BEGIN;

CREATE OR REPLACE FUNCTION public.sync_loyverse_receipts_to_canonical(
  p_business_id uuid,
  p_connection_id uuid,
  p_currency text,
  p_timezone text DEFAULT 'Asia/Dubai',
  p_execute boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $fn$
DECLARE
  v_source_id uuid;
  v_source_count integer;
  v_connection_count integer;
  v_receipt_count integer;
  v_distinct_receipts integer;
  v_invalid_count integer;
  v_time_zone_exists boolean;
  v_inserted integer := 0;
  v_updated integer := 0;
  v_unchanged integer := 0;
  v_affected integer;
BEGIN
  IF p_business_id IS NULL OR p_connection_id IS NULL THEN
    RAISE EXCEPTION 'Business and connection identifiers are required';
  END IF;
  IF p_currency IS NULL OR p_currency !~ '^[A-Z]{3}$' THEN
    RAISE EXCEPTION 'Explicit ISO 4217 currency code required';
  END IF;
  IF p_timezone IS NULL THEN
    RAISE EXCEPTION 'Explicit reporting timezone required';
  END IF;
  SELECT EXISTS(SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name = p_timezone)
    INTO v_time_zone_exists;
  IF NOT v_time_zone_exists THEN
    RAISE EXCEPTION 'Unknown IANA timezone';
  END IF;

  -- Lock the per-business connection row while an execution is running.
  -- This function must never infer a connection from receipt provider alone.
  PERFORM 1 FROM public.pos_connections c
   WHERE c.id = p_connection_id AND c.business_id = p_business_id
     AND c.provider = 'loyverse'
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Loyverse connection not found for business';
  END IF;
  SELECT count(*) INTO v_connection_count
    FROM public.pos_connections c
   WHERE c.business_id = p_business_id AND c.provider = 'loyverse';
  IF v_connection_count <> 1 THEN
    RAISE EXCEPTION 'Expected exactly one Loyverse connection for this business';
  END IF;

  SELECT count(*)
    INTO v_source_count
    FROM public.business_data_sources s
   WHERE s.business_id = p_business_id
     AND s.source_key = 'loyverse:connection:' || p_connection_id::text
     AND s.source_kind = 'pos_api'
     AND s.provider = 'loyverse'
     AND s.status = 'active';
  IF v_source_count <> 1 THEN
    RAISE EXCEPTION 'Expected exactly one matching active Loyverse source; found %', v_source_count;
  END IF;
  SELECT s.id INTO STRICT v_source_id
    FROM public.business_data_sources s
   WHERE s.business_id = p_business_id
     AND s.source_key = 'loyverse:connection:' || p_connection_id::text
     AND s.source_kind = 'pos_api'
     AND s.provider = 'loyverse'
     AND s.status = 'active';

  SELECT count(*), count(DISTINCT r.external_receipt_number)
    INTO v_receipt_count, v_distinct_receipts
    FROM public.pos_sales r
   WHERE r.business_id = p_business_id AND r.provider = 'loyverse';
  IF v_receipt_count <> v_distinct_receipts THEN
    RAISE EXCEPTION 'Duplicate provider receipt numbers: cannot safely canonicalize';
  END IF;

  SELECT count(*) INTO v_invalid_count
    FROM public.pos_sales r
   WHERE r.business_id = p_business_id AND r.provider = 'loyverse'
     AND (
       r.receipt_type NOT IN ('SALE', 'REFUND')
       OR r.receipt_type IS NULL
       OR r.external_receipt_number IS NULL
       OR length(pg_catalog.btrim(r.external_receipt_number)) NOT BETWEEN 1 AND 120
       OR r.total_money IS NULL OR r.total_money < 0
       OR r.total_tax < 0 OR r.total_discount < 0
       OR (r.related_receipt_number IS NOT NULL AND r.receipt_type <> 'REFUND')
       OR (r.related_receipt_number IS NOT NULL AND
           length(pg_catalog.btrim(r.related_receipt_number)) NOT BETWEEN 1 AND 120)
     );
  IF v_invalid_count > 0 THEN
    RAISE EXCEPTION 'Found % unsupported/invalid Loyverse receipts; no rows written', v_invalid_count;
  END IF;

  IF NOT COALESCE(p_execute, false) THEN
    RETURN pg_catalog.jsonb_build_object(
      'success', true, 'preview_only', true, 'database_writes', 0,
      'receipts', v_receipt_count, 'currency', p_currency,
      'timezone', p_timezone, 'source_id', v_source_id,
      'reporting_state_on_insert', 'pending_review'
    );
  END IF;

  -- Repeated invocations may be safely run: unique source+external ID and an
  -- upsert that only changes differing content. No automatic approval.
  -- If a previously reviewed financial row changes, mark it pending again.
  WITH source_rows AS (
    SELECT r.*,
      (r.receipt_date AT TIME ZONE p_timezone)::date AS local_date
    FROM public.pos_sales r
    WHERE r.business_id = p_business_id AND r.provider = 'loyverse'
  ), added AS (
    INSERT INTO public.business_sales_transactions (
      business_id, source_id, external_transaction_id, transaction_date,
      transaction_type, currency, total_amount, tax_amount, discount_amount,
      refund_of_external_transaction_id, is_cancelled, source_updated_at,
      import_job_id, reporting_state
    )
    SELECT p_business_id, v_source_id, r.external_receipt_number,
      r.local_date, r.receipt_type, p_currency,
      r.total_money, r.total_tax, r.total_discount,
      r.related_receipt_number, r.cancelled_at IS NOT NULL,
      r.source_updated_at, NULL, 'pending_review'
    FROM source_rows r
    ON CONFLICT ON CONSTRAINT business_sales_transactions_idempotent
    DO UPDATE SET
      transaction_date = EXCLUDED.transaction_date,
      transaction_type = EXCLUDED.transaction_type,
      currency = EXCLUDED.currency,
      total_amount = EXCLUDED.total_amount,
      tax_amount = EXCLUDED.tax_amount,
      discount_amount = EXCLUDED.discount_amount,
      refund_of_external_transaction_id = EXCLUDED.refund_of_external_transaction_id,
      is_cancelled = EXCLUDED.is_cancelled,
      source_updated_at = EXCLUDED.source_updated_at,
      reporting_state = 'pending_review',
      updated_at = now()
    WHERE (
      business_sales_transactions.transaction_date,
      business_sales_transactions.transaction_type,
      business_sales_transactions.currency,
      business_sales_transactions.total_amount,
      business_sales_transactions.tax_amount,
      business_sales_transactions.discount_amount,
      business_sales_transactions.refund_of_external_transaction_id,
      business_sales_transactions.is_cancelled,
      business_sales_transactions.source_updated_at
    ) IS DISTINCT FROM (
      EXCLUDED.transaction_date, EXCLUDED.transaction_type,
      EXCLUDED.currency, EXCLUDED.total_amount, EXCLUDED.tax_amount,
      EXCLUDED.discount_amount, EXCLUDED.refund_of_external_transaction_id,
      EXCLUDED.is_cancelled, EXCLUDED.source_updated_at
    )
    RETURNING (xmax = 0) AS was_inserted
  )
  SELECT count(*) FILTER (WHERE was_inserted),
         count(*) FILTER (WHERE NOT was_inserted)
    INTO v_inserted, v_updated
    FROM added;

  v_unchanged := v_receipt_count - v_inserted - v_updated;
  RETURN pg_catalog.jsonb_build_object(
    'success', true, 'preview_only', false,
    'receipts', v_receipt_count, 'inserted', v_inserted,
    'updated', v_updated, 'unchanged', v_unchanged,
    'currency', p_currency, 'timezone', p_timezone,
    'source_id', v_source_id, 'reporting_state_on_insert', 'pending_review'
  );
END;
$fn$;

REVOKE ALL ON FUNCTION public.sync_loyverse_receipts_to_canonical(uuid, uuid, text, text, boolean)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.sync_loyverse_receipts_to_canonical(uuid, uuid, text, text, boolean)
  TO service_role;
COMMENT ON FUNCTION public.sync_loyverse_receipts_to_canonical(uuid, uuid, text, text, boolean) IS
  'Explicit-currency, timezone-aware Loyverse-to-canonical adapter. Preview by default. For trusted server only; all inserts remain pending_review and changes trigger re-review. Does not remove stale sales or resolve cross-source duplicates.';
COMMIT;
