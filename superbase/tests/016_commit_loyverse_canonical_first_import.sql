-- BusinessPilot / Step 11F-I: guarded FIRST permanent canonical Loyverse import.
-- For the verified DEVELOPMENT business only: exactly one Loyverse connection,
-- exactly two active SALE receipts totaling AED 88.00, with no other Loyverse receipts.
-- Run entire script as postgres. A failed assertion aborts the transaction.
-- This script DOES COMMIT on success (unlike Test 015).
-- Do not run again after successful import; future syncs need a separate review.
BEGIN;
SET LOCAL ROLE service_role;

DO $test$
DECLARE
  v_business_id uuid;
  v_connection_id uuid;
  v_source_id uuid;
  v_conn_count integer;
  v_existing_source_count integer;
  v_receipt_count integer;
  v_receipt_amount numeric;
  v_before_total bigint;
  v_after_total bigint;
  v_new_count bigint;
  v_new_amount numeric;
  v_wrong_count bigint;
  v_result jsonb;
  v_second jsonb;
BEGIN
  SELECT count(*) INTO v_conn_count
  FROM public.pos_connections WHERE provider = 'loyverse';
  IF v_conn_count <> 1 THEN
    RAISE EXCEPTION 'STOP: expected exactly one development Loyverse connection, found %', v_conn_count;
  END IF;
  SELECT business_id, id INTO STRICT v_business_id, v_connection_id
  FROM public.pos_connections WHERE provider = 'loyverse';

  SELECT id INTO STRICT v_source_id
  FROM public.business_data_sources
  WHERE business_id = v_business_id
    AND source_key = 'loyverse:connection:' || v_connection_id::text
    AND source_kind = 'pos_api' AND provider = 'loyverse' AND status = 'active';

  SELECT count(*), COALESCE(sum(total_money),0)
  INTO v_receipt_count, v_receipt_amount
  FROM public.pos_sales
  WHERE business_id = v_business_id AND provider = 'loyverse';
  IF v_receipt_count <> 2 OR v_receipt_amount <> 88.00 THEN
    RAISE EXCEPTION 'STOP: expected exactly two Loyverse receipts summing AED 88.00, got % and %',
      v_receipt_count, v_receipt_amount;
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.pos_sales
    WHERE business_id = v_business_id AND provider = 'loyverse'
      AND (receipt_type <> 'SALE' OR cancelled_at IS NOT NULL OR total_money < 0
           OR (receipt_date AT TIME ZONE 'UTC')::date IS DISTINCT FROM
              (receipt_date AT TIME ZONE 'Asia/Dubai')::date)
  ) THEN
    RAISE EXCEPTION 'STOP: unexpected refund/cancellation/negative amount or date boundary; review mapping first';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.pos_sales
    WHERE business_id = v_business_id AND provider = 'loyverse'
      AND external_receipt_number = '1-0001' AND total_money = 12.00
  ) OR NOT EXISTS (
    SELECT 1 FROM public.pos_sales
    WHERE business_id = v_business_id AND provider = 'loyverse'
      AND external_receipt_number = '1-0002' AND total_money = 76.00
  ) THEN
    RAISE EXCEPTION 'STOP: test receipts or amounts differ from last verification';
  END IF;

  SELECT count(*) INTO v_existing_source_count
  FROM public.business_sales_transactions
  WHERE business_id = v_business_id AND source_id = v_source_id;
  IF v_existing_source_count <> 0 THEN
    RAISE EXCEPTION 'STOP: canonical Loyverse records already exist (%); do not re-run first import',
      v_existing_source_count;
  END IF;
  SELECT count(*) INTO v_before_total
  FROM public.business_sales_transactions WHERE business_id = v_business_id;

  SELECT public.sync_loyverse_receipts_to_canonical(
    v_business_id, v_connection_id, 'AED', 'Asia/Dubai', true
  ) INTO v_result;
  IF v_result->>'success' IS DISTINCT FROM 'true'
    OR v_result->>'preview_only' IS DISTINCT FROM 'false'
    OR (v_result->>'receipts')::int IS DISTINCT FROM 2
    OR (v_result->>'inserted')::int IS DISTINCT FROM 2
    OR (v_result->>'updated')::int IS DISTINCT FROM 0
    OR (v_result->>'unchanged')::int IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'STOP: unexpected first-import response: %', v_result;
  END IF;

  SELECT count(*), COALESCE(sum(total_amount), 0)
  INTO v_new_count, v_new_amount
  FROM public.business_sales_transactions
  WHERE business_id = v_business_id AND source_id = v_source_id;
  IF v_new_count <> 2 OR v_new_amount <> 88.00 THEN
    RAISE EXCEPTION 'STOP: canonical count / amount incorrect: count %, amount %',
      v_new_count, v_new_amount;
  END IF;

  SELECT count(*) INTO v_wrong_count
  FROM public.pos_sales p
  LEFT JOIN public.business_sales_transactions t
    ON t.business_id = p.business_id AND t.source_id = v_source_id
   AND t.external_transaction_id = p.external_receipt_number
  WHERE p.business_id = v_business_id AND p.provider = 'loyverse'
    AND (
      t.id IS NULL
      OR t.transaction_date IS DISTINCT FROM (p.receipt_date AT TIME ZONE 'Asia/Dubai')::date
      OR t.transaction_type IS DISTINCT FROM p.receipt_type
      OR t.currency IS DISTINCT FROM 'AED'
      OR t.total_amount IS DISTINCT FROM p.total_money
      OR t.tax_amount IS DISTINCT FROM p.total_tax
      OR t.discount_amount IS DISTINCT FROM p.total_discount
      OR t.source_updated_at IS DISTINCT FROM p.source_updated_at
      OR t.is_cancelled IS DISTINCT FROM false
      OR t.reporting_state IS DISTINCT FROM 'pending_review'
      OR t.import_job_id IS NOT NULL
    );
  IF v_wrong_count <> 0 THEN
    RAISE EXCEPTION 'STOP: % receipts mapped incorrectly', v_wrong_count;
  END IF;

  -- Idempotency, within the same transaction, before allowing COMMIT.
  SELECT public.sync_loyverse_receipts_to_canonical(
    v_business_id, v_connection_id, 'AED', 'Asia/Dubai', true
  ) INTO v_second;
  IF v_second->>'success' IS DISTINCT FROM 'true'
    OR (v_second->>'inserted')::int IS DISTINCT FROM 0
    OR (v_second->>'updated')::int IS DISTINCT FROM 0
    OR (v_second->>'unchanged')::int IS DISTINCT FROM 2 THEN
    RAISE EXCEPTION 'STOP: second run failed idempotency: %', v_second;
  END IF;
  SELECT count(*) INTO v_after_total
  FROM public.business_sales_transactions WHERE business_id = v_business_id;
  IF v_after_total <> v_before_total + 2 THEN
    RAISE EXCEPTION 'STOP: unexpected total canonical row change: % to %',
      v_before_total, v_after_total;
  END IF;

  RAISE NOTICE 'PASS: two Loyverse sales (AED 88.00) mapped to pending_review';
  RAISE NOTICE 'PASS: second execution changed no rows';
  RAISE NOTICE 'PASS: existing canonical transactions preserved';
  RAISE NOTICE 'COMMIT authorized by all checks for business % and source %',
    v_business_id, v_source_id;
END
$test$;

COMMIT;

-- Run this after the committed transaction, in a fresh query if preferred.
SELECT
  s.source_key,
  t.currency,
  t.reporting_state,
  count(*) AS canonical_loyverse_transactions,
  sum(t.total_amount) AS canonical_loyverse_amount
FROM public.business_sales_transactions t
JOIN public.business_data_sources s ON s.id = t.source_id AND s.business_id = t.business_id
WHERE s.provider = 'loyverse' AND s.source_kind = 'pos_api'
GROUP BY s.source_key, t.currency, t.reporting_state;
