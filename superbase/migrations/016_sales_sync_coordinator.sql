-- BusinessPilot migration 016: backend-only receipts sync coordination.
-- Requires migration 015 and service_role SELECT on businesses.
-- No sales records are altered by this migration.
BEGIN;

CREATE OR REPLACE FUNCTION public.start_receipts_sync(
  p_business_id uuid,
  p_window_start timestamptz,
  p_window_end timestamptz
) RETURNS uuid
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE
  v_checkpoint timestamptz;
  v_run_id uuid;
BEGIN
  IF p_business_id IS NULL OR p_window_start IS NULL OR p_window_end IS NULL
     OR p_window_end <= p_window_start
     OR p_window_end - p_window_start > interval '30 days'
     OR p_window_end > now() THEN
    RAISE EXCEPTION 'Invalid sync window';
  END IF;

  -- Serialize start/recovery/finalization per tenant and resource.
  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('businesspilot:receipts:' || p_business_id::text, 0)
  );

  IF NOT EXISTS (SELECT 1 FROM public.businesses WHERE id = p_business_id) THEN
    RAISE EXCEPTION 'Business not found';
  END IF;

  -- Recover only truly expired running records. Their old IDs are fenced
  -- off by status checks in heartbeat and completion.
  UPDATE public.pos_sync_runs
     SET status = 'failed', error_code = 'LEASE_EXPIRED',
         finished_at = now(), updated_at = now()
   WHERE business_id = p_business_id AND provider = 'loyverse'
     AND resource = 'receipts' AND status = 'running'
     AND lease_expires_at <= now();

  IF EXISTS (
    SELECT 1 FROM public.pos_sync_runs
    WHERE business_id = p_business_id AND provider = 'loyverse'
      AND resource = 'receipts' AND status = 'running'
  ) THEN
    RAISE EXCEPTION 'Sync already running';
  END IF;

  SELECT last_completed_window_end INTO v_checkpoint
    FROM public.pos_sync_state
   WHERE business_id = p_business_id AND provider = 'loyverse'
     AND resource = 'receipts';

  -- Existing checkpoint cannot be skipped or moved backwards. An initial
  -- bootstrap window is explicitly chosen by the coordinator caller.
  IF v_checkpoint IS NOT NULL AND
     (p_window_start > v_checkpoint OR p_window_end <= v_checkpoint) THEN
    RAISE EXCEPTION 'Sync window does not extend checkpoint contiguously';
  END IF;

  INSERT INTO public.pos_sync_runs (
    business_id, provider, resource, window_start, window_end, status,
    lease_expires_at
  ) VALUES (
    p_business_id, 'loyverse', 'receipts', p_window_start, p_window_end,
    'running', now() + interval '5 minutes'
  ) RETURNING id INTO v_run_id;

  RETURN v_run_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.heartbeat_receipts_sync(
  p_run_id uuid,
  p_pages_fetched integer,
  p_receipts_fetched integer,
  p_receipts_saved integer
) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
BEGIN
  IF p_run_id IS NULL OR p_pages_fetched IS NULL
     OR p_receipts_fetched IS NULL OR p_receipts_saved IS NULL
     OR p_pages_fetched < 0 OR p_receipts_fetched < 0
     OR p_receipts_saved < 0 OR p_receipts_saved > p_receipts_fetched THEN
    RAISE EXCEPTION 'Invalid sync progress';
  END IF;

  UPDATE public.pos_sync_runs
     SET pages_fetched = p_pages_fetched,
         receipts_fetched = p_receipts_fetched,
         receipts_saved = p_receipts_saved,
         lease_expires_at = now() + interval '5 minutes',
         updated_at = now()
   WHERE id = p_run_id AND provider = 'loyverse' AND resource = 'receipts'
     AND status = 'running' AND lease_expires_at > now()
     AND started_at > now() - interval '15 minutes'
     AND pages_fetched <= p_pages_fetched
     AND receipts_fetched <= p_receipts_fetched
     AND receipts_saved <= p_receipts_saved;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sync lease expired or progress invalid';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.finish_receipts_sync(
  p_run_id uuid,
  p_source_exhausted boolean
) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE
  v_run public.pos_sync_runs%ROWTYPE;
  v_checkpoint timestamptz;
BEGIN
  IF p_run_id IS NULL OR p_source_exhausted IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Cannot finish an incomplete sync';
  END IF;

  -- Read business ID to choose the SAME advisory lock as start().
  -- Re-read and lock the run after taking that advisory lock.
  SELECT * INTO v_run FROM public.pos_sync_runs WHERE id = p_run_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sync run not found';
  END IF;

  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('businesspilot:receipts:' || v_run.business_id::text, 0)
  );

  SELECT * INTO v_run FROM public.pos_sync_runs
    WHERE id = p_run_id FOR UPDATE;

  IF v_run.status <> 'running' OR v_run.lease_expires_at <= now()
     OR v_run.started_at <= now() - interval '15 minutes'
     OR v_run.pages_fetched < 1
     OR v_run.receipts_saved <> v_run.receipts_fetched THEN
    RAISE EXCEPTION 'Sync is incomplete or its lease has expired';
  END IF;

  SELECT last_completed_window_end INTO v_checkpoint
    FROM public.pos_sync_state
   WHERE business_id = v_run.business_id AND provider = 'loyverse'
     AND resource = 'receipts';

  IF v_checkpoint IS NOT NULL AND
     (v_run.window_start > v_checkpoint OR v_run.window_end <= v_checkpoint) THEN
    RAISE EXCEPTION 'Checkpoint gap or stale sync completion';
  END IF;

  -- Run completion and checkpoint advancement are one database transaction.
  UPDATE public.pos_sync_runs
     SET status = 'completed', finished_at = now(), updated_at = now(),
         error_code = NULL
   WHERE id = p_run_id;

  INSERT INTO public.pos_sync_state (
    business_id, provider, resource, last_completed_window_end,
    last_successful_run_id, updated_at
  ) VALUES (
    v_run.business_id, 'loyverse', 'receipts', v_run.window_end,
    p_run_id, now()
  ) ON CONFLICT (business_id, provider, resource)
    DO UPDATE SET
      last_completed_window_end = EXCLUDED.last_completed_window_end,
      last_successful_run_id = EXCLUDED.last_successful_run_id,
      updated_at = now();
END;
$$;

CREATE OR REPLACE FUNCTION public.fail_receipts_sync(
  p_run_id uuid,
  p_error_code text
) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
BEGIN
  IF p_run_id IS NULL OR p_error_code IS NULL
     OR p_error_code !~ '^[A-Z][A-Z0-9_]{2,39}$' THEN
    RAISE EXCEPTION 'Invalid safe error code';
  END IF;

  UPDATE public.pos_sync_runs
     SET status = 'failed', error_code = p_error_code,
         finished_at = now(), updated_at = now()
   WHERE id = p_run_id AND status = 'running';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sync run is not running';
  END IF;
  -- The checkpoint is NEVER advanced by a failed run.
END;
$$;

REVOKE ALL ON FUNCTION public.start_receipts_sync(uuid,timestamptz,timestamptz)
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.heartbeat_receipts_sync(uuid,integer,integer,integer)
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.finish_receipts_sync(uuid,boolean)
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.fail_receipts_sync(uuid,text)
  FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.start_receipts_sync(uuid,timestamptz,timestamptz) TO service_role;
GRANT EXECUTE ON FUNCTION public.heartbeat_receipts_sync(uuid,integer,integer,integer) TO service_role;
GRANT EXECUTE ON FUNCTION public.finish_receipts_sync(uuid,boolean) TO service_role;
GRANT EXECUTE ON FUNCTION public.fail_receipts_sync(uuid,text) TO service_role;

COMMIT;
