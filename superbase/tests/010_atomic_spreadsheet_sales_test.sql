-- BusinessPilot Step 11E-O: Migration 021 behavioral test
-- Run FULL script as postgres in Supabase SQL Editor.
-- Every test record is rolled back. Does NOT modify existing sales permanently.
BEGIN;

DO $$
DECLARE
  v_business uuid;
  v_source uuid;
  v_job uuid;
  v_key text := 'spreadsheet:test_' || replace(gen_random_uuid()::text, '-', '');
BEGIN
  SELECT id INTO v_business FROM public.businesses ORDER BY id LIMIT 1;
  IF v_business IS NULL THEN
    RAISE EXCEPTION 'TEST PREREQUISITE: no business exists';
  END IF;

  INSERT INTO public.business_data_sources
    (business_id, source_key, source_kind, provider, display_name, status)
  VALUES (v_business, v_key, 'spreadsheet', NULL, 'Temporary SQL test source', 'active')
  RETURNING id INTO v_source;

  INSERT INTO public.spreadsheet_import_jobs
    (business_id, source_id, dataset_type, status, import_key,
     original_format, total_rows, valid_rows)
  VALUES (v_business, v_source, 'sales_transactions', 'importing',
          'test_' || replace(gen_random_uuid()::text, '-', ''),
          'csv', 10, 10)
  RETURNING id INTO v_job;

  PERFORM set_config('businesspilot_test.business_id', v_business::text, true);
  PERFORM set_config('businesspilot_test.source_id', v_source::text, true);
  PERFORM set_config('businesspilot_test.job_id', v_job::text, true);
END $$;

-- The RPC is restricted to service_role. Exercise the actual deployment grants.
SET LOCAL ROLE service_role;

DO $$
DECLARE
  b uuid := current_setting('businesspilot_test.business_id')::uuid;
  s uuid := current_setting('businesspilot_test.source_id')::uuid;
  j uuid := current_setting('businesspilot_test.job_id')::uuid;
  v jsonb;
  v_count integer;
  v_state text;
BEGIN
  -- TEST 1: initial insert of two normalized rows
  SELECT public.save_spreadsheet_sales_atomic(b,s,j,'[
    {"external_transaction_id":"TEST-001","transaction_type":"SALE","transaction_date":"2026-11-20","currency":"AED","total_amount":76.00,"tax_amount":0,"store_name":"Demo Store","payment_method":"Cash"},
    {"external_transaction_id":"TEST-002","transaction_type":"SALE","transaction_date":"2026-11-21","currency":"AED","total_amount":25.50,"tax_amount":1.25,"store_name":"Demo Store","payment_method":"Card"}
  ]'::jsonb) INTO v;
  IF v->>'inserted' <> '2' OR v->>'processed' <> '2' OR v->>'updated' <> '0' THEN
    RAISE EXCEPTION 'TEST 1 failed: initial insert counts %', v;
  END IF;
  SELECT count(*) INTO v_count FROM public.business_sales_transactions
    WHERE business_id=b AND source_id=s;
  IF v_count <> 2 THEN RAISE EXCEPTION 'TEST 1 failed: count %', v_count; END IF;
  RAISE NOTICE 'PASS 1: initial two-row insert';

  -- TEST 2: identical reimport is idempotent
  SELECT public.save_spreadsheet_sales_atomic(b,s,j,'[
    {"external_transaction_id":"TEST-001","transaction_type":"SALE","transaction_date":"2026-11-20","currency":"AED","total_amount":76.00,"tax_amount":0,"store_name":"Demo Store","payment_method":"Cash"},
    {"external_transaction_id":"TEST-002","transaction_type":"SALE","transaction_date":"2026-11-21","currency":"AED","total_amount":25.50,"tax_amount":1.25,"store_name":"Demo Store","payment_method":"Card"}
  ]'::jsonb) INTO v;
  IF v->>'unchanged' <> '2' OR v->>'inserted' <> '0' THEN
    RAISE EXCEPTION 'TEST 2 failed: expected unchanged=2, got %', v;
  END IF;
  SELECT count(*) INTO v_count FROM public.business_sales_transactions
    WHERE business_id=b AND source_id=s;
  IF v_count <> 2 THEN RAISE EXCEPTION 'TEST 2 failed: duplicate row count %', v_count; END IF;
  RAISE NOTICE 'PASS 2: exact reimport does not duplicate';

  -- TEST 3: a changed row returns to pending_review
  UPDATE public.business_sales_transactions SET reporting_state='approved'
    WHERE business_id=b AND source_id=s AND external_transaction_id='TEST-001';
  SELECT public.save_spreadsheet_sales_atomic(b,s,j,'[
    {"external_transaction_id":"TEST-001","transaction_type":"SALE","transaction_date":"2026-11-20","currency":"AED","total_amount":80.00,"tax_amount":0,"store_name":"Demo Store","payment_method":"Cash"}
  ]'::jsonb) INTO v;
  SELECT reporting_state INTO v_state FROM public.business_sales_transactions
    WHERE business_id=b AND source_id=s AND external_transaction_id='TEST-001';
  IF v->>'updated' <> '1' OR v_state <> 'pending_review' THEN
    RAISE EXCEPTION 'TEST 3 failed: changed row result %, state %', v,v_state;
  END IF;
  RAISE NOTICE 'PASS 3: changed row reopens review';

  -- TEST 4: an invalid second row rolls back the valid first row in the same call
  BEGIN
    PERFORM public.save_spreadsheet_sales_atomic(b,s,j,'[
      {"external_transaction_id":"TEST-ROLLBACK","transaction_type":"SALE","transaction_date":"2026-11-20","currency":"AED","total_amount":5.00},
      {"external_transaction_id":"TEST-BAD","transaction_type":"SALE","transaction_date":"2026-11-20","currency":"AED","total_amount":-1}
    ]'::jsonb);
    RAISE EXCEPTION 'TEST 4 failed: invalid amount was accepted';
  EXCEPTION WHEN sqlstate '22023' THEN
    NULL;
  END;
  SELECT count(*) INTO v_count FROM public.business_sales_transactions
    WHERE business_id=b AND source_id=s AND external_transaction_id='TEST-ROLLBACK';
  IF v_count <> 0 THEN RAISE EXCEPTION 'TEST 4 failed: partial write survived'; END IF;
  RAISE NOTICE 'PASS 4: invalid second row rolls back whole call';

  -- TEST 5: a duplicate ID within a single batch is rejected and rolled back
  BEGIN
    PERFORM public.save_spreadsheet_sales_atomic(b,s,j,'[
      {"external_transaction_id":"TEST-DUP","transaction_type":"SALE","transaction_date":"2026-11-20","currency":"AED","total_amount":5},
      {"external_transaction_id":"TEST-DUP","transaction_type":"SALE","transaction_date":"2026-11-20","currency":"AED","total_amount":5}
    ]'::jsonb);
    RAISE EXCEPTION 'TEST 5 failed: same-batch duplicate was accepted';
  EXCEPTION WHEN sqlstate '22023' THEN NULL;
  END;
  SELECT count(*) INTO v_count FROM public.business_sales_transactions
    WHERE business_id=b AND source_id=s AND external_transaction_id='TEST-DUP';
  IF v_count <> 0 THEN RAISE EXCEPTION 'TEST 5 failed: duplicate test wrote a row'; END IF;
  RAISE NOTICE 'PASS 5: same-batch duplicates rejected';

  -- TEST 6: completed job cannot write more rows
  UPDATE public.spreadsheet_import_jobs SET status='completed',finished_at=now()
    WHERE id=j AND business_id=b;
  BEGIN
    PERFORM public.save_spreadsheet_sales_atomic(b,s,j,'[
      {"external_transaction_id":"TEST-CLOSED","transaction_type":"SALE","transaction_date":"2026-11-20","currency":"AED","total_amount":5}
    ]'::jsonb);
    RAISE EXCEPTION 'TEST 6 failed: completed job accepted a write';
  EXCEPTION WHEN sqlstate '22023' THEN NULL;
  END;
  SELECT count(*) INTO v_count FROM public.business_sales_transactions
    WHERE business_id=b AND source_id=s AND external_transaction_id='TEST-CLOSED';
  IF v_count <> 0 THEN RAISE EXCEPTION 'TEST 6 failed: closed job wrote a row'; END IF;
  RAISE NOTICE 'PASS 6: completed job cannot import';

  -- TEST 7: source/business mismatch cannot write
  UPDATE public.spreadsheet_import_jobs SET status='importing',finished_at=NULL
    WHERE id=j AND business_id=b;
  BEGIN
    PERFORM public.save_spreadsheet_sales_atomic(b, gen_random_uuid(),j,'[
      {"external_transaction_id":"TEST-MISMATCH","transaction_type":"SALE","transaction_date":"2026-11-20","currency":"AED","total_amount":5}
    ]'::jsonb);
    RAISE EXCEPTION 'TEST 7 failed: mismatched source accepted';
  EXCEPTION WHEN sqlstate '22023' THEN NULL;
  END;
  RAISE NOTICE 'PASS 7: mismatched source cannot import';
END $$;

RESET ROLE;
ROLLBACK;
-- Expected final SQL Editor status: Success. No rows returned.
-- Every synthetic source/job/transaction and all test changes are rolled back.
