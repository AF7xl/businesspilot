-- BusinessPilot Step 11E-R | Test 011
-- Functional tests of Migration 023. All synthetic changes are rolled back.
-- Run the ENTIRE script in one Supabase SQL Editor execution as postgres.
-- Prerequisite: an active spreadsheet source with an active sales mapping template.
BEGIN;
SET LOCAL ROLE service_role;

DO $test$
DECLARE
  v_business uuid;
  v_source uuid;
  v_template uuid;
  v_complete_job uuid := gen_random_uuid();
  v_incomplete_job uuid := gen_random_uuid();
  v_failed_job uuid := gen_random_uuid();
  v_failed_running_job uuid := gen_random_uuid();
  v_result jsonb;
  v_key text := 'test011:' || replace(gen_random_uuid()::text, '-', '');
  v_status text;
  v_count integer;
BEGIN
  SELECT s.business_id, s.id, t.id
    INTO v_business, v_source, v_template
  FROM public.business_data_sources s
  JOIN public.spreadsheet_mapping_templates t
    ON t.business_id = s.business_id AND t.source_id = s.id
  WHERE s.source_kind = 'spreadsheet' AND s.status = 'active'
    AND t.dataset_type = 'sales_transactions' AND t.is_active = true
  ORDER BY t.created_at DESC
  LIMIT 1;

  IF v_business IS NULL THEN
    RAISE EXCEPTION 'test_prerequisite_missing: active spreadsheet source and sales mapping template required';
  END IF;

  INSERT INTO public.spreadsheet_import_jobs
    (id, business_id, source_id, mapping_template_id, dataset_type,
     status, import_key, file_sha256, original_format, total_rows, valid_rows)
  VALUES
    (v_complete_job, v_business, v_source, v_template, 'sales_transactions',
     'importing', v_key || ':complete', repeat('a', 64), 'csv', 1, 1),
    (v_incomplete_job, v_business, v_source, v_template, 'sales_transactions',
     'importing', v_key || ':incomplete', repeat('b', 64), 'csv', 1, 1),
    (v_failed_job, v_business, v_source, v_template, 'sales_transactions',
     'created', v_key || ':failed_created', repeat('c', 64), 'csv', 1, 0),
    (v_failed_running_job, v_business, v_source, v_template, 'sales_transactions',
     'importing', v_key || ':failed_running', repeat('d', 64), 'csv', 1, 1);

  INSERT INTO public.business_sales_transactions
    (business_id, source_id, external_transaction_id, transaction_date,
     transaction_type, currency, total_amount, import_job_id)
  VALUES
    (v_business, v_source, v_key || ':receipt', DATE '2026-11-20',
     'SALE', 'AED', 76.00, v_complete_job);

  -- 1: Cannot claim completion if the job owns no saved transactions.
  BEGIN
    PERFORM public.complete_spreadsheet_sales_job(v_business, v_incomplete_job, 1, 0, 0);
    RAISE EXCEPTION 'FAIL: incomplete job incorrectly completed';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    NULL;
  END;
  SELECT status INTO v_status FROM public.spreadsheet_import_jobs WHERE id = v_incomplete_job;
  IF v_status <> 'importing' THEN RAISE EXCEPTION 'FAIL: incomplete job status changed'; END IF;

  -- 2: A matching saved transaction permits successful completion.
  v_result := public.complete_spreadsheet_sales_job(v_business, v_complete_job, 1, 0, 0);
  IF v_result->>'status' <> 'completed' OR v_result->>'reports_automatically_approved' <> 'false' THEN
    -- The actual return key is reports_automatically_approved (boolean JSON).
    RAISE EXCEPTION 'FAIL: completion response unexpected: %', v_result;
  END IF;
  SELECT status INTO v_status FROM public.spreadsheet_import_jobs WHERE id = v_complete_job;
  IF v_status <> 'completed' THEN RAISE EXCEPTION 'FAIL: completed job status incorrect'; END IF;

  -- 3: Completed import remains pending review (never auto-approved).
  SELECT count(*) INTO v_count FROM public.business_sales_transactions
  WHERE import_job_id = v_complete_job AND reporting_state = 'pending_review';
  IF v_count <> 1 THEN RAISE EXCEPTION 'FAIL: transaction not pending review'; END IF;

  -- 4: A created job can be failed with a safe error code.
  v_result := public.fail_spreadsheet_sales_job(v_business, v_failed_job, 'csv_validation_failed');
  IF v_result->>'status' <> 'failed' THEN RAISE EXCEPTION 'FAIL: created job failure not recorded'; END IF;

  -- 5: An importing job can be failed without deleting its data.
  v_result := public.fail_spreadsheet_sales_job(v_business, v_failed_running_job, 'worker_interrupted');
  IF v_result->>'status' <> 'failed' OR v_result->>'sales_deleted' <> '0' THEN
    RAISE EXCEPTION 'FAIL: importing job failure not recorded';
  END IF;

  -- 6: Completed jobs cannot be failed afterwards.
  BEGIN
    PERFORM public.fail_spreadsheet_sales_job(v_business, v_complete_job, 'not_allowed');
    RAISE EXCEPTION 'FAIL: completed job was failed';
  EXCEPTION WHEN SQLSTATE '22023' THEN NULL;
  END;

  -- 7: Invalid error codes are rejected.
  BEGIN
    PERFORM public.fail_spreadsheet_sales_job(v_business, v_incomplete_job, 'raw error with secrets!');
    RAISE EXCEPTION 'FAIL: unsafe error code accepted';
  EXCEPTION WHEN SQLSTATE '22023' THEN NULL;
  END;

  -- 8: Wrong business ID cannot access another business's job.
  BEGIN
    PERFORM public.fail_spreadsheet_sales_job(gen_random_uuid(), v_incomplete_job, 'wrong_business');
    RAISE EXCEPTION 'FAIL: cross-business job mutation accepted';
  EXCEPTION WHEN SQLSTATE '22023' THEN NULL;
  END;

  RAISE NOTICE 'BusinessPilot Test 011: all 8 checks PASSED; ROLLBACK will discard synthetic rows';
END;
$test$;

ROLLBACK;
