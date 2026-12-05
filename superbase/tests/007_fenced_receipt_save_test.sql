-- Step 11D-E: validates lease fencing. Fully rolled back.
-- Requires one business without running sync; runs as SQL Editor postgres.
BEGIN;
SET LOCAL ROLE service_role;
DO $$
DECLARE
  v_business uuid;
  v_run uuid;
  v_blocked boolean;
  v_end timestamptz := now() - interval '1 hour';
  v_fake jsonb := '{"receipt_number":"TEST-DO-NOT-SAVE", "source_updated_at":"2020-01-01T00:00:00Z"}'::jsonb;
BEGIN
  SELECT id INTO v_business FROM public.businesses
  WHERE NOT EXISTS (
    SELECT 1 FROM public.pos_sync_runs r
    WHERE r.business_id = businesses.id AND r.status = 'running'
  ) ORDER BY created_at LIMIT 1;
  IF v_business IS NULL THEN RAISE EXCEPTION 'No idle test business available'; END IF;

  -- Test a run in the past; it may overlap a checkpoint but cannot skip it.
  -- If a checkpoint already exists use that timestamp to keep continuity.
  SELECT COALESCE(last_completed_window_end, v_end - interval '1 hour')
  INTO v_end FROM public.pos_sync_state
  WHERE business_id = v_business AND provider = 'loyverse' AND resource = 'receipts';
  IF NOT FOUND THEN v_end := now() - interval '1 hour'; END IF;
  IF v_end > now() - interval '1 minute' THEN
    RAISE EXCEPTION 'Checkpoint too recent for this test; no changes';
  END IF;
  v_run := public.start_receipts_sync(
    v_business, v_end - interval '1 hour', v_end + interval '30 seconds');

  -- Timestamp outside the selected window must be rejected before
  -- reaching the atomic receipt writer.
  v_blocked := false;
  BEGIN
    PERFORM public.save_pos_receipt_for_sync_run(v_run, v_fake);
  EXCEPTION WHEN OTHERS THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Out-of-window write accepted'; END IF;
  RAISE NOTICE 'PASS 1: Out-of-window receipt rejected';

  PERFORM public.fail_receipts_sync(v_run, 'TEST_STOPPED');
  v_blocked := false;
  BEGIN
    PERFORM public.save_pos_receipt_for_sync_run(v_run, v_fake);
  EXCEPTION WHEN OTHERS THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Failed run allowed receipt write'; END IF;
  RAISE NOTICE 'PASS 2: Failed sync run is fenced';

  IF EXISTS (SELECT 1 FROM public.pos_sales
    WHERE external_receipt_number = 'TEST-DO-NOT-SAVE' AND business_id = v_business)
  THEN RAISE EXCEPTION 'Unexpected test sale persisted'; END IF;
  RAISE NOTICE 'PASS 3: No test sale written';
  RAISE NOTICE 'ALL 3 FENCING CHECKS PASSED; ROLLBACK NEXT';
END;
$$;
ROLLBACK;
