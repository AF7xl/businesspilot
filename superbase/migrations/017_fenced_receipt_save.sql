-- BusinessPilot 017: atomic run-lease fencing for each receipt write.
-- Requires migrations 013-016. Does not touch existing receipts.
BEGIN;

CREATE OR REPLACE FUNCTION public.save_pos_receipt_for_sync_run(
  p_run_id uuid,
  p_receipt jsonb
) RETURNS uuid
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE
  v_run public.pos_sync_runs%ROWTYPE;
  v_receipt_updated_at timestamptz;
  v_sale_id uuid;
BEGIN
  IF p_run_id IS NULL OR p_receipt IS NULL OR jsonb_typeof(p_receipt) <> 'object' THEN
    RAISE EXCEPTION 'Invalid receipt save arguments';
  END IF;

  -- Lock the run until the nested atomic receipt save commits. A lease
  -- recovery, failure or finalization must wait for this transaction.
  SELECT * INTO v_run FROM public.pos_sync_runs WHERE id = p_run_id FOR UPDATE;
  IF NOT FOUND OR v_run.provider <> 'loyverse'
    OR v_run.resource <> 'receipts' OR v_run.status <> 'running'
    OR v_run.lease_expires_at <= now()
    OR v_run.started_at <= now() - interval '15 minutes' THEN
    RAISE EXCEPTION 'Sync run is not active';
  END IF;

  IF jsonb_typeof(p_receipt->'source_updated_at') <> 'string' THEN
    RAISE EXCEPTION 'Receipt update timestamp required';
  END IF;
  BEGIN
    v_receipt_updated_at := (p_receipt->>'source_updated_at')::timestamptz;
  EXCEPTION WHEN invalid_datetime_format OR datetime_field_overflow THEN
    RAISE EXCEPTION 'Invalid receipt update timestamp';
  END;
  -- Loyverse search uses the fixed updated_at window. Reject any
  -- unrelated receipt even if a caller makes a mapping mistake.
  IF v_receipt_updated_at IS NULL
     OR v_receipt_updated_at < v_run.window_start
     OR v_receipt_updated_at > v_run.window_end THEN
    RAISE EXCEPTION 'Receipt outside sync window';
  END IF;

  v_sale_id := public.save_pos_receipt_atomic(v_run.business_id, p_receipt);
  RETURN v_sale_id;
END;
$$;

REVOKE ALL ON FUNCTION public.save_pos_receipt_for_sync_run(uuid,jsonb)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.save_pos_receipt_for_sync_run(uuid,jsonb)
  TO service_role;
COMMIT;
