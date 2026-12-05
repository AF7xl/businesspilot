-- BusinessPilot Step 11F-H / Test 015
-- Execute the ENTIRE script together as postgres in Supabase SQL Editor.
-- A transaction encloses both executions; final ROLLBACK removes all test changes.
-- Requires migrations 027-029 and the already-tested 2 Loyverse SALE receipts.
-- DO NOT remove the final ROLLBACK.
BEGIN;
SET LOCAL ROLE service_role;

DO $test$
DECLARE
  v_b uuid;
  v_c uuid;
  v_s uuid;
  v_connection_count integer;
  v_receipts integer;
  v_before_all bigint;
  v_before_source bigint;
  v_after_all bigint;
  v_after_source bigint;
  v_expected_amount numeric;
  v_first jsonb;
  v_second jsonb;
  v_bad_count integer;
BEGIN
  SELECT count(*) INTO v_connection_count
  FROM public.pos_connections
  WHERE provider = 'loyverse';
  IF v_connection_count <> 1 THEN
    RAISE EXCEPTION 'TEST SETUP: expected one Loyverse connection, found %', v_connection_count;
  END IF;

  SELECT business_id, id INTO STRICT v_b, v_c
  FROM public.pos_connections WHERE provider = 'loyverse';

  SELECT id INTO STRICT v_s
  FROM public.business_data_sources
  WHERE business_id = v_b
    AND source_key = 'loyverse:connection:' || v_c::text
    AND source_kind = 'pos_api' AND provider = 'loyverse' AND status = 'active';

  SELECT count(*), coalesce(sum(total_money),0)
  INTO v_receipts, v_expected_amount
  FROM public.pos_sales
  WHERE business_id = v_b AND provider = 'loyverse'
    AND receipt_type = 'SALE' AND cancelled_at IS NULL;

  IF v_receipts <> 2 OR v_expected_amount <> 88.00 THEN
    RAISE EXCEPTION 'TEST SETUP: expected 2 active SALE receipts totalling AED 88.00, got % receipts totalling %',
      v_receipts, v_expected_amount;
  END IF;

  SELECT count(*) INTO v_before_all
  FROM public.business_sales_transactions WHERE business_id = v_b;
  SELECT count(*) INTO v_before_source
  FROM public.business_sales_transactions WHERE business_id = v_b AND source_id = v_s;

  -- This test is for a source not yet imported. Prevents accidental modification
  -- of previously reviewed/approved records in a real database.
  IF v_before_source <> 0 THEN
    RAISE EXCEPTION 'TEST SETUP: canonical Loyverse records already exist; no test writes attempted';
  END IF;

  SELECT public.sync_loyverse_receipts_to_canonical(v_b, v_c, 'AED', 'Asia/Dubai', true)
  INTO v_first;

  IF v_first->>'success' IS DISTINCT FROM 'true'
     OR v_first->>'preview_only' IS DISTINCT FROM 'false'
     OR (v_first->>'receipts')::integer <> 2
     OR (v_first->>'inserted')::integer <> 2
     OR (v_first->>'updated')::integer <> 0
     OR (v_first->>'unchanged')::integer <> 0 THEN
    RAISE EXCEPTION 'FAIL first adapter execution: %', v_first;
  END IF;

  SELECT count(*) INTO v_after_source
  FROM public.business_sales_transactions WHERE business_id = v_b AND source_id = v_s;

  IF v_after_source <> 2 THEN
    RAISE EXCEPTION 'FAIL expected 2 canonical Loyverse rows after first run, found %', v_after_source;
  END IF;

  -- Field-by-field compare, using the required explicit reporting timezone.
  SELECT count(*) INTO v_bad_count
  FROM public.pos_sales p
  LEFT JOIN public.business_sales_transactions t
    ON t.business_id = p.business_id
   AND t.source_id = v_s
   AND t.external_transaction_id = p.external_receipt_number
  WHERE p.business_id = v_b AND p.provider = 'loyverse'
    AND (
      t.id IS NULL
      OR t.transaction_date IS DISTINCT FROM (p.receipt_date AT TIME ZONE 'Asia/Dubai')::date
      OR t.transaction_type IS DISTINCT FROM p.receipt_type
      OR t.currency IS DISTINCT FROM 'AED'
      OR t.total_amount IS DISTINCT FROM p.total_money
      OR t.tax_amount IS DISTINCT FROM p.total_tax
      OR t.discount_amount IS DISTINCT FROM p.total_discount
      OR t.refund_of_external_transaction_id IS DISTINCT FROM p.related_receipt_number
      OR t.is_cancelled IS DISTINCT FROM (p.cancelled_at IS NOT NULL)
      OR t.source_updated_at IS DISTINCT FROM p.source_updated_at
      OR t.reporting_state IS DISTINCT FROM 'pending_review'
      OR t.import_job_id IS NOT NULL
    );
  IF v_bad_count <> 0 THEN
    RAISE EXCEPTION 'FAIL: % Loyverse receipts have incorrect canonical mappings', v_bad_count;
  END IF;

  SELECT public.sync_loyverse_receipts_to_canonical(v_b, v_c, 'AED', 'Asia/Dubai', true)
  INTO v_second;

  IF v_second->>'success' IS DISTINCT FROM 'true'
     OR (v_second->>'receipts')::integer <> 2
     OR (v_second->>'inserted')::integer <> 0
     OR (v_second->>'updated')::integer <> 0
     OR (v_second->>'unchanged')::integer <> 2 THEN
    RAISE EXCEPTION 'FAIL repeat/idempotency test: %', v_second;
  END IF;

  SELECT count(*) INTO v_after_all
  FROM public.business_sales_transactions WHERE business_id = v_b;
  IF v_after_all <> v_before_all + 2 THEN
    RAISE EXCEPTION 'FAIL: transaction count change expected +2, saw %', v_after_all - v_before_all;
  END IF;

  SELECT count(*) INTO v_bad_count
  FROM (
    SELECT external_transaction_id
    FROM public.business_sales_transactions
    WHERE business_id = v_b AND source_id = v_s
    GROUP BY external_transaction_id HAVING count(*) > 1
  ) AS duplicates;
  IF v_bad_count <> 0 THEN
    RAISE EXCEPTION 'FAIL: duplicate canonical Loyverse IDs detected';
  END IF;

  RAISE NOTICE 'PASS Test 015: first execute inserted 2 rows totalling AED 88.00';
  RAISE NOTICE 'PASS Test 015: receipt dates, amounts, taxes and review states mapped';
  RAISE NOTICE 'PASS Test 015: second execute inserted/updated 0, unchanged 2';
  RAISE NOTICE 'PASS Test 015: canonical CSV and other source records untouched';
  RAISE NOTICE 'ALL CHANGES WILL BE ROLLED BACK';
END
$test$;

ROLLBACK;
