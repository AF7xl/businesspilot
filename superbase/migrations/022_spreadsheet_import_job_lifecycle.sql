-- BusinessPilot Step 11E-P / Migration 022
-- Server-side import job creation and controlled transition into 'importing'.
-- Only trusted backend may invoke. No CSV/sales records are written here.
-- Existing Loyverse functions and tables are untouched.
BEGIN;

CREATE OR REPLACE FUNCTION public.prepare_spreadsheet_sales_job(
  p_business_id uuid,
  p_source_id uuid,
  p_template_id uuid,
  p_import_key text,
  p_file_sha256 text,
  p_total_rows integer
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
  IF p_business_id IS NULL OR p_source_id IS NULL OR p_template_id IS NULL
     OR p_import_key IS NULL OR length(p_import_key) NOT BETWEEN 8 AND 160
     OR p_import_key !~ '^[a-zA-Z0-9:_-]+$'
     OR p_file_sha256 IS NULL OR p_file_sha256 !~ '^[0-9a-f]{64}$'
     OR p_total_rows IS NULL OR p_total_rows < 1 OR p_total_rows > 500 THEN
    RAISE EXCEPTION 'invalid_job_request' USING ERRCODE = '22023';
  END IF;

  -- Lock this data source to serialize competing job registrations for its key.
  PERFORM 1 FROM public.business_data_sources s
  WHERE s.business_id = p_business_id AND s.id = p_source_id
    AND s.source_kind = 'spreadsheet' AND s.status = 'active'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'invalid_spreadsheet_source' USING ERRCODE = '22023';
  END IF;

  PERFORM 1 FROM public.spreadsheet_mapping_templates t
  WHERE t.business_id = p_business_id AND t.source_id = p_source_id
    AND t.id = p_template_id AND t.dataset_type = 'sales_transactions'
    AND t.is_active = true;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'invalid_mapping_template' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_job
  FROM public.spreadsheet_import_jobs j
  WHERE j.business_id = p_business_id AND j.source_id = p_source_id
    AND j.import_key = p_import_key
  FOR UPDATE;

  IF FOUND THEN
    -- Reuse an existing job only when its file and mapping identity match.
    -- No silent reset of a completed/failed/in-progress job.
    IF v_job.mapping_template_id IS DISTINCT FROM p_template_id
       OR v_job.file_sha256 IS DISTINCT FROM p_file_sha256
       OR v_job.total_rows IS DISTINCT FROM p_total_rows
       OR v_job.dataset_type <> 'sales_transactions'
       OR v_job.original_format <> 'csv' THEN
      RAISE EXCEPTION 'import_key_conflict' USING ERRCODE = '23505';
    END IF;
    RETURN jsonb_build_object('job_id', v_job.id, 'status', v_job.status,
      'created', false, 'database_sales_writes', 0);
  END IF;

  INSERT INTO public.spreadsheet_import_jobs (
    business_id, source_id, mapping_template_id, dataset_type,
    status, import_key, file_sha256, original_format,
    total_rows, valid_rows
  ) VALUES (
    p_business_id, p_source_id, p_template_id, 'sales_transactions',
    'created', p_import_key, p_file_sha256, 'csv',
    p_total_rows, 0
  ) RETURNING * INTO v_job;

  RETURN jsonb_build_object('job_id', v_job.id, 'status', v_job.status,
    'created', true, 'database_sales_writes', 0);
END;
$$;

-- The trusted backend calls this ONLY after re-parsing and validating the
-- complete CSV payload, including count, mapping, formatting and duplicates.
-- This function cannot independently verify raw uploaded bytes; that remains
-- the future Edge Function's responsibility.
CREATE OR REPLACE FUNCTION public.start_verified_spreadsheet_sales_job(
  p_business_id uuid,
  p_job_id uuid,
  p_file_sha256 text,
  p_total_rows integer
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
    OR p_file_sha256 IS NULL OR p_file_sha256 !~ '^[0-9a-f]{64}$'
    OR p_total_rows IS NULL OR p_total_rows < 1 OR p_total_rows > 500 THEN
    RAISE EXCEPTION 'invalid_start_request' USING ERRCODE = '22023';
  END IF;

  SELECT j.* INTO v_job
  FROM public.spreadsheet_import_jobs j
  JOIN public.business_data_sources s
    ON s.id = j.source_id AND s.business_id = j.business_id
  WHERE j.id = p_job_id AND j.business_id = p_business_id
    AND j.dataset_type = 'sales_transactions'
    AND j.original_format = 'csv'
    AND j.file_sha256 = p_file_sha256
    AND j.total_rows = p_total_rows
    AND s.source_kind = 'spreadsheet' AND s.status = 'active'
  FOR UPDATE OF j;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'import_job_not_found_or_changed' USING ERRCODE = '22023';
  END IF;
  IF v_job.status <> 'created' OR v_job.imported_rows <> 0 THEN
    RAISE EXCEPTION 'invalid_import_job_status' USING ERRCODE = '22023';
  END IF;

  UPDATE public.spreadsheet_import_jobs
  SET status = 'importing', valid_rows = p_total_rows, updated_at = now()
  WHERE id = p_job_id AND business_id = p_business_id;

  RETURN jsonb_build_object('job_id', p_job_id, 'status', 'importing',
    'database_sales_writes', 0);
END;
$$;

REVOKE ALL ON FUNCTION public.prepare_spreadsheet_sales_job(uuid,uuid,uuid,text,text,integer)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.prepare_spreadsheet_sales_job(uuid,uuid,uuid,text,text,integer)
  TO service_role;
REVOKE ALL ON FUNCTION public.start_verified_spreadsheet_sales_job(uuid,uuid,text,integer)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.start_verified_spreadsheet_sales_job(uuid,uuid,text,integer)
  TO service_role;

COMMIT;
