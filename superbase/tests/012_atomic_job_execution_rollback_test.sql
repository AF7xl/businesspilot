-- BusinessPilot Step 11E-S | Test 012
-- Validate Migration 024 against synthetic CSV transactions.
-- Run the ENTIRE script as postgres in Supabase SQL Editor.
-- PRECONDITION: an existing active spreadsheet source and active sales mapping template.
-- Final ROLLBACK leaves real jobs and sales unchanged.
BEGIN;
SET LOCAL ROLE service_role;

DO $test$
DECLARE
  v_business uuid;
  v_source uuid;
  v_template uuid;
  v_job uuid;
  v_bad_job uuid;
  v_hash text := repeat('a', 64);
  v_bad_hash text := repeat('b', 64);
  v_key text := 'test012_' || replace(gen_random_uuid()::text, '-', '');
  v_rows jsonb;
  v_bad_rows jsonb;
  v_result jsonb;
  v_job_status text;
  v_job_valid integer;
  v_job_imported integer;
  v_job_skipped integer;
  v_sale_count bigint;
  v_pending_count bigint;
  v_failed boolean;
BEGIN
  -- Use an existing source/template but create ONLY synthetic, rolled-back jobs.
  SELECT s.business_id, s.id, t.id
  INTO v_business, v_source, v_template
  FROM public.business_data_sources AS s
  JOIN public.spreadsheet_mapping_templates AS t
    ON t.business_id = s.business_id AND t.source_id = s.id
  WHERE s.source_kind = 'spreadsheet'
    AND s.status = 'active'
    AND t.dataset_type = 'sales_transactions'
    AND t.is_active = true
  ORDER BY t.created_at DESC
  LIMIT 1;
  IF v_business IS NULL THEN
    RAISE EXCEPTION 'PREREQUISITE: active spreadsheet source and sales mapping template not found';
  END IF;

  v_rows := jsonb_build_array(
    jsonb_build_object('external_transaction_id', v_key || '_001',
      'transaction_type', 'SALE', 'transaction_date', '2026-11-20',
      'currency', 'AED', 'total_amount', 76.00, 'tax_amount', 0,
      'store_name', 'Synthetic Store', 'payment_method', 'Cash'),
    jsonb_build_object('external_transaction_id', v_key || '_002',
      'transaction_type', 'SALE', 'transaction_date', '2026-11-21',
      'currency', 'AED', 'total_amount', 25.50, 'tax_amount', 1.25,
      'store_name', 'Synthetic Store', 'payment_method', 'Card')
  );

  -- 1. Prepare a synthetic job with two rows.
  v_result := public.prepare_spreadsheet_sales_job(
    v_business, v_source, v_template, v_key || '_good', v_hash, 2);
  v_job := (v_result->>'job_id')::uuid;
  IF v_result->>'status' <> 'created' OR v_job IS NULL THEN
    RAISE EXCEPTION 'FAIL 1: prepared job result unexpected: %', v_result;
  END IF;
  RAISE NOTICE 'PASS 1: job prepared';

  -- 2. All operations finish atomically, counts match.
  v_result := public.execute_spreadsheet_sales_job_atomic(
    v_business, v_job, v_hash, v_rows);
  IF v_result->>'success' <> 'true' OR v_result->>'status' <> 'completed'
     OR v_result->>'rows_processed' <> '2' OR v_result->>'inserted' <> '2'
     OR v_result->>'updated' <> '0' OR v_result->>'unchanged' <> '0'
     OR v_result->>'reports_automatically_approved' <> 'false' THEN
    RAISE EXCEPTION 'FAIL 2: atomic execution result unexpected: %', v_result;
  END IF;
  RAISE NOTICE 'PASS 2: two rows saved and job completed atomically';

  -- 3. Validate persisted state within the test transaction.
  SELECT status, valid_rows, imported_rows, skipped_rows
    INTO v_job_status, v_job_valid, v_job_imported, v_job_skipped
  FROM public.spreadsheet_import_jobs WHERE id = v_job;
  SELECT count(*), count(*) FILTER (WHERE reporting_state = 'pending_review')
    INTO v_sale_count, v_pending_count
  FROM public.business_sales_transactions
  WHERE business_id = v_business AND source_id = v_source
    AND import_job_id = v_job;
  IF v_job_status <> 'completed' OR v_job_valid <> 2
     OR v_job_imported <> 2 OR v_job_skipped <> 0
     OR v_sale_count <> 2 OR v_pending_count <> 2 THEN
    RAISE EXCEPTION 'FAIL 3: job counters or sales review state incorrect';
  END IF;
  RAISE NOTICE 'PASS 3: counters correct; transactions pending review';

  -- 4. The same completed job cannot run twice or create duplicates.
  v_failed := false;
  BEGIN
    PERFORM public.execute_spreadsheet_sales_job_atomic(
      v_business, v_job, v_hash, v_rows);
  EXCEPTION WHEN SQLSTATE '22023' THEN v_failed := true;
  END;
  IF NOT v_failed THEN RAISE EXCEPTION 'FAIL 4: completed job was rerun'; END IF;
  SELECT count(*) INTO v_sale_count
  FROM public.business_sales_transactions
  WHERE business_id = v_business AND source_id = v_source
    AND external_transaction_id IN (v_key || '_001', v_key || '_002');
  IF v_sale_count <> 2 THEN RAISE EXCEPTION 'FAIL 4: duplicate transaction records'; END IF;
  RAISE NOTICE 'PASS 4: completed job cannot rerun; no duplicates';

  -- 5. The file hash must match the prepared job before any state change.
  v_result := public.prepare_spreadsheet_sales_job(
    v_business, v_source, v_template, v_key || '_bad', v_bad_hash, 2);
  v_bad_job := (v_result->>'job_id')::uuid;
  v_failed := false;
  BEGIN
    PERFORM public.execute_spreadsheet_sales_job_atomic(
      v_business, v_bad_job, v_hash, v_rows);
  EXCEPTION WHEN SQLSTATE '22023' THEN v_failed := true;
  END;
  IF NOT v_failed THEN RAISE EXCEPTION 'FAIL 5: incorrect file hash accepted'; END IF;
  SELECT status INTO v_job_status FROM public.spreadsheet_import_jobs WHERE id = v_bad_job;
  IF v_job_status <> 'created' THEN RAISE EXCEPTION 'FAIL 5: job unexpectedly transitioned'; END IF;
  RAISE NOTICE 'PASS 5: incorrect file hash rejected';

  -- 6. A bad second row causes the whole job + sales write to roll back.
  v_bad_rows := jsonb_build_array(
    jsonb_build_object('external_transaction_id', v_key || '_rollback',
      'transaction_type', 'SALE', 'transaction_date', '2026-11-20',
      'currency', 'AED', 'total_amount', 7.00),
    jsonb_build_object('external_transaction_id', v_key || '_invalid',
      'transaction_type', 'SALE', 'transaction_date', '2026-11-20',
      'currency', 'AED', 'total_amount', -1)
  );
  v_failed := false;
  BEGIN
    PERFORM public.execute_spreadsheet_sales_job_atomic(
      v_business, v_bad_job, v_bad_hash, v_bad_rows);
  EXCEPTION WHEN SQLSTATE '22023' THEN v_failed := true;
  END;
  IF NOT v_failed THEN RAISE EXCEPTION 'FAIL 6: invalid row accepted'; END IF;
  SELECT status INTO v_job_status FROM public.spreadsheet_import_jobs WHERE id = v_bad_job;
  SELECT count(*) INTO v_sale_count FROM public.business_sales_transactions
    WHERE business_id = v_business AND source_id = v_source
      AND external_transaction_id = v_key || '_rollback';
  IF v_job_status <> 'created' OR v_sale_count <> 0 THEN
    RAISE EXCEPTION 'FAIL 6: partial job state or sales persisted';
  END IF;
  RAISE NOTICE 'PASS 6: invalid row rolls back job and transaction';

  -- 7. A wrong organization cannot execute another organization's job.
  v_failed := false;
  BEGIN
    PERFORM public.execute_spreadsheet_sales_job_atomic(
      gen_random_uuid(), v_bad_job, v_bad_hash, v_rows);
  EXCEPTION WHEN SQLSTATE '22023' THEN v_failed := true;
  END;
  IF NOT v_failed THEN RAISE EXCEPTION 'FAIL 7: wrong business was accepted'; END IF;
  RAISE NOTICE 'PASS 7: business boundary enforced';

  -- 8. More than 100 input rows must be rejected before any job write.
  v_failed := false;
  BEGIN
    PERFORM public.execute_spreadsheet_sales_job_atomic(
      v_business, v_bad_job, v_bad_hash,
      (SELECT jsonb_agg(v_rows->0) FROM generate_series(1, 101)));
  EXCEPTION WHEN SQLSTATE '22023' THEN v_failed := true;
  END;
  IF NOT v_failed THEN RAISE EXCEPTION 'FAIL 8: over-limit batch was accepted'; END IF;
  SELECT status INTO v_job_status FROM public.spreadsheet_import_jobs WHERE id = v_bad_job;
  IF v_job_status <> 'created' THEN RAISE EXCEPTION 'FAIL 8: over-limit job transitioned'; END IF;
  RAISE NOTICE 'PASS 8: 100-row safety limit enforced';

  RAISE NOTICE 'BusinessPilot Test 012: ALL 8 CHECKS PASSED. Final ROLLBACK discards synthetic writes.';
END;
$test$;

ROLLBACK;
