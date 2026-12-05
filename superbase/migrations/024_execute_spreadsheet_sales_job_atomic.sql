-- BusinessPilot Migration 024 / Step 11E-S
-- Atomically start a prepared spreadsheet job, save a bounded batch,
-- and mark it completed in ONE PostgreSQL transaction.
-- Requires migrations 018-023. No changes to existing Loyverse tables.
-- Installation alone performs no imports and does not modify existing jobs.
BEGIN;

CREATE OR REPLACE FUNCTION public.execute_spreadsheet_sales_job_atomic(
  p_business_id uuid,
  p_job_id uuid,
  p_file_sha256 text,
  p_rows jsonb
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_job public.spreadsheet_import_jobs%ROWTYPE;
  v_started jsonb;
  v_saved jsonb;
  v_finished jsonb;
  v_row_count integer;
  v_inserted integer;
  v_updated integer;
  v_unchanged integer;
BEGIN
  -- Defense in depth even if function EXECUTE grants are changed later.
  IF current_user <> 'service_role' THEN
    RAISE EXCEPTION 'backend_only' USING ERRCODE = '42501';
  END IF;

  IF p_business_id IS NULL OR p_job_id IS NULL
    OR p_file_sha256 IS NULL
    OR p_file_sha256 !~ '^[0-9a-f]{64}$'
    OR p_rows IS NULL OR jsonb_typeof(p_rows) <> 'array' THEN
    RAISE EXCEPTION 'invalid_execution_request' USING ERRCODE = '22023';
  END IF;

  v_row_count := jsonb_array_length(p_rows);
  -- Pilot safety cap. The larger importer will use a tested chunk coordinator.
  IF v_row_count < 1 OR v_row_count > 100 THEN
    RAISE EXCEPTION 'invalid_batch_size' USING ERRCODE = '22023';
  END IF;

  -- Serializes concurrent attempts for this exact job; must still be created,
  -- never completed/failed/importing. All checks and writes are in one TX.
  SELECT * INTO v_job
  FROM public.spreadsheet_import_jobs
  WHERE id = p_job_id AND business_id = p_business_id
    AND dataset_type = 'sales_transactions'
    AND original_format = 'csv'
  FOR UPDATE;

  IF NOT FOUND
    OR v_job.status <> 'created'
    OR v_job.file_sha256 IS DISTINCT FROM p_file_sha256
    OR v_job.total_rows <> v_row_count
    OR v_job.imported_rows <> 0 THEN
    RAISE EXCEPTION 'job_not_eligible_for_execution' USING ERRCODE = '22023';
  END IF;

  -- These three RPCs run in THIS function's database transaction.
  -- Any exception causes ALL three operations to roll back.
  v_started := public.start_verified_spreadsheet_sales_job(
    p_business_id, p_job_id, p_file_sha256, v_row_count
  );

  v_saved := public.save_spreadsheet_sales_atomic(
    p_business_id, v_job.source_id, p_job_id, p_rows
  );

  v_inserted := (v_saved->>'inserted')::integer;
  v_updated := (v_saved->>'updated')::integer;
  v_unchanged := (v_saved->>'unchanged')::integer;

  IF (v_saved->>'processed')::integer <> v_row_count
     OR v_inserted + v_updated + v_unchanged <> v_row_count THEN
    RAISE EXCEPTION 'import_count_mismatch' USING ERRCODE = '22023';
  END IF;

  v_finished := public.complete_spreadsheet_sales_job(
    p_business_id, p_job_id, v_inserted, v_updated, v_unchanged
  );

  IF v_started->>'status' <> 'importing'
     OR v_finished->>'status' <> 'completed' THEN
    RAISE EXCEPTION 'import_job_not_completed' USING ERRCODE = '22023';
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'job_id', p_job_id,
    'status', 'completed',
    'rows_processed', v_row_count,
    'inserted', v_inserted,
    'updated', v_updated,
    'unchanged', v_unchanged,
    'reporting_state', 'pending_review',
    'reports_automatically_approved', false
  );
END;
$$;

REVOKE ALL ON FUNCTION public.execute_spreadsheet_sales_job_atomic(uuid,uuid,text,jsonb)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.execute_spreadsheet_sales_job_atomic(uuid,uuid,text,jsonb)
  TO service_role;

COMMENT ON FUNCTION public.execute_spreadsheet_sales_job_atomic(uuid,uuid,text,jsonb) IS
  'Single-transaction execution of a prepared CSV job and up to 100 normalized transactions; service-role only, pending review by default.';

COMMIT;
