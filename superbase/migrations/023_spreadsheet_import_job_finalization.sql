-- BusinessPilot Step 11E-R / Migration 023
-- Backend-only safe finalization and failure recording for CSV import jobs.
-- Additive: does not modify any existing Loyverse tables or sales records.
-- Requires migrations 018 through 022.
BEGIN;

CREATE OR REPLACE FUNCTION public.complete_spreadsheet_sales_job(
  p_business_id uuid,
  p_job_id uuid,
  p_inserted integer,
  p_updated integer,
  p_unchanged integer
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_job public.spreadsheet_import_jobs%ROWTYPE;
  v_changed integer;
  v_rows_owned_by_job bigint;
BEGIN
  IF current_user <> 'service_role' THEN
    RAISE EXCEPTION 'backend_only' USING ERRCODE = '42501';
  END IF;
  IF p_business_id IS NULL OR p_job_id IS NULL
    OR p_inserted IS NULL OR p_updated IS NULL OR p_unchanged IS NULL
    OR p_inserted < 0 OR p_updated < 0 OR p_unchanged < 0 THEN
    RAISE EXCEPTION 'invalid_completion_request' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_job
  FROM public.spreadsheet_import_jobs
  WHERE business_id = p_business_id AND id = p_job_id
    AND dataset_type = 'sales_transactions'
  FOR UPDATE;

  IF NOT FOUND OR v_job.status <> 'importing' THEN
    RAISE EXCEPTION 'job_not_importing' USING ERRCODE = '22023';
  END IF;

  IF p_inserted::bigint + p_updated::bigint + p_unchanged::bigint
     <> v_job.total_rows::bigint
     OR v_job.valid_rows <> v_job.total_rows THEN
    RAISE EXCEPTION 'incomplete_import_counts' USING ERRCODE = '22023';
  END IF;

  v_changed := p_inserted + p_updated;

  -- Check that saved or updated rows attributed to this job actually exist.
  -- An unchanged duplicate retains its original import_job_id, by design.
  SELECT count(*) INTO v_rows_owned_by_job
  FROM public.business_sales_transactions
  WHERE business_id = p_business_id
    AND source_id = v_job.source_id
    AND import_job_id = p_job_id;

  IF v_rows_owned_by_job <> v_changed THEN
    RAISE EXCEPTION 'saved_transaction_count_mismatch' USING ERRCODE = '22023';
  END IF;

  UPDATE public.spreadsheet_import_jobs
  SET status = 'completed',
      imported_rows = v_changed,
      skipped_rows = p_unchanged,
      rejected_rows = 0,
      error_code = NULL,
      finished_at = now(),
      updated_at = now()
  WHERE business_id = p_business_id AND id = p_job_id;

  RETURN jsonb_build_object(
    'job_id', p_job_id, 'status', 'completed',
    'rows_processed', v_job.total_rows,
    'rows_inserted', p_inserted,
    'rows_updated', p_updated,
    'rows_unchanged', p_unchanged,
    'reporting_state', 'pending_review',
    'reports_automatically_approved', false
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.fail_spreadsheet_sales_job(
  p_business_id uuid,
  p_job_id uuid,
  p_error_code text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_job public.spreadsheet_import_jobs%ROWTYPE;
BEGIN
  IF current_user <> 'service_role' THEN
    RAISE EXCEPTION 'backend_only' USING ERRCODE = '42501';
  END IF;
  IF p_business_id IS NULL OR p_job_id IS NULL
    OR p_error_code IS NULL
    OR p_error_code !~ '^[a-z][a-z0-9_]{2,63}$' THEN
    RAISE EXCEPTION 'invalid_failure_request' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_job
  FROM public.spreadsheet_import_jobs
  WHERE business_id = p_business_id AND id = p_job_id
    AND dataset_type = 'sales_transactions'
  FOR UPDATE;

  IF NOT FOUND OR v_job.status NOT IN ('created', 'importing') THEN
    RAISE EXCEPTION 'job_cannot_be_failed' USING ERRCODE = '22023';
  END IF;

  UPDATE public.spreadsheet_import_jobs
  SET status = 'failed', error_code = p_error_code,
      finished_at = now(), updated_at = now()
  WHERE business_id = p_business_id AND id = p_job_id;

  -- Never erase partially saved rows. They remain pending_review and can
  -- be reconciled separately; a failed job cannot claim completion.
  RETURN jsonb_build_object(
    'job_id', p_job_id, 'status', 'failed',
    'error_code', p_error_code,
    'sales_deleted', 0,
    'reporting_approved', false
  );
END;
$$;

REVOKE ALL ON FUNCTION public.complete_spreadsheet_sales_job(uuid,uuid,integer,integer,integer)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.complete_spreadsheet_sales_job(uuid,uuid,integer,integer,integer)
  TO service_role;

REVOKE ALL ON FUNCTION public.fail_spreadsheet_sales_job(uuid,uuid,text)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.fail_spreadsheet_sales_job(uuid,uuid,text)
  TO service_role;

COMMIT;
