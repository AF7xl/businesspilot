-- BusinessPilot Test 006: sync coordination and lease fencing.
-- Execute as postgres in SQL Editor. The entire test rolls back.
BEGIN;
SET LOCAL ROLE service_role;

DO $$
DECLARE
  v_business uuid;
  v_run1 uuid;
  v_run2 uuid;
  v_run3 uuid;
  v_end timestamptz := now() - interval '2 hours';
  v_checkpoint timestamptz;
  v_count integer;
  v_error_caught boolean;
BEGIN
  SELECT id INTO v_business FROM public.businesses ORDER BY created_at LIMIT 1;
  IF v_business IS NULL THEN RAISE EXCEPTION 'No test business exists'; END IF;

  -- Preserve existing sync state: test only an as-yet-unused business.
  IF EXISTS (SELECT 1 FROM public.pos_sync_runs WHERE business_id = v_business)
     OR EXISTS (SELECT 1 FROM public.pos_sync_state WHERE business_id = v_business) THEN
    RAISE EXCEPTION 'Test needs a business without any sync history; no changes made';
  END IF;

  v_run1 := public.start_receipts_sync(v_business, v_end - interval '1 day', v_end);
  RAISE NOTICE 'PASS 1: Started run';

  v_error_caught := false;
  BEGIN
    PERFORM public.start_receipts_sync(v_business, v_end - interval '1 day', v_end);
  EXCEPTION WHEN OTHERS THEN v_error_caught := true;
  END;
  IF NOT v_error_caught THEN RAISE EXCEPTION 'Concurrent run was accepted'; END IF;
  RAISE NOTICE 'PASS 2: Second active run rejected';

  PERFORM public.heartbeat_receipts_sync(v_run1, 1, 3, 2);
  v_error_caught := false;
  BEGIN
    PERFORM public.heartbeat_receipts_sync(v_run1, 0, 3, 2);
  EXCEPTION WHEN OTHERS THEN v_error_caught := true;
  END;
  IF NOT v_error_caught THEN RAISE EXCEPTION 'Regressing progress accepted'; END IF;
  RAISE NOTICE 'PASS 3: Progress is monotonic';

  v_error_caught := false;
  BEGIN
    PERFORM public.finish_receipts_sync(v_run1, true);
  EXCEPTION WHEN OTHERS THEN v_error_caught := true;
  END;
  IF NOT v_error_caught THEN RAISE EXCEPTION 'Incomplete sync finalized'; END IF;
  RAISE NOTICE 'PASS 4: Incomplete run cannot advance checkpoint';

  PERFORM public.heartbeat_receipts_sync(v_run1, 1, 3, 3);
  PERFORM public.finish_receipts_sync(v_run1, true);
  SELECT last_completed_window_end INTO v_checkpoint
    FROM public.pos_sync_state WHERE business_id = v_business;
  IF v_checkpoint IS DISTINCT FROM v_end THEN
    RAISE EXCEPTION 'Checkpoint did not advance';
  END IF;
  RAISE NOTICE 'PASS 5: Completion advanced checkpoint atomically';

  v_error_caught := false;
  BEGIN
    PERFORM public.start_receipts_sync(v_business,
      v_end + interval '1 second', v_end + interval '1 hour');
  EXCEPTION WHEN OTHERS THEN v_error_caught := true;
  END;
  IF NOT v_error_caught THEN RAISE EXCEPTION 'Checkpoint gap accepted'; END IF;
  RAISE NOTICE 'PASS 6: Checkpoint gaps rejected';

  v_run2 := public.start_receipts_sync(v_business,
    v_end - interval '5 minutes', v_end + interval '30 minutes');
  PERFORM public.heartbeat_receipts_sync(v_run2, 1, 2, 1);
  PERFORM public.fail_receipts_sync(v_run2, 'TEST_FAILURE');
  SELECT last_completed_window_end INTO v_checkpoint
    FROM public.pos_sync_state WHERE business_id = v_business;
  IF v_checkpoint IS DISTINCT FROM v_end THEN
    RAISE EXCEPTION 'Failed run advanced checkpoint';
  END IF;
  RAISE NOTICE 'PASS 7: Failed run leaves checkpoint unchanged';

  v_run2 := public.start_receipts_sync(v_business,
    v_end - interval '5 minutes', v_end + interval '30 minutes');
  UPDATE public.pos_sync_runs SET lease_expires_at = now() - interval '1 second'
   WHERE id = v_run2;
  v_run3 := public.start_receipts_sync(v_business,
    v_end - interval '5 minutes', v_end + interval '30 minutes');

  SELECT count(*) INTO v_count FROM public.pos_sync_runs
    WHERE id = v_run2 AND status = 'failed' AND error_code = 'LEASE_EXPIRED';
  IF v_count <> 1 THEN RAISE EXCEPTION 'Stale lease not recovered'; END IF;

  v_error_caught := false;
  BEGIN
    PERFORM public.heartbeat_receipts_sync(v_run2, 1, 1, 1);
  EXCEPTION WHEN OTHERS THEN v_error_caught := true;
  END;
  IF NOT v_error_caught THEN RAISE EXCEPTION 'Stale worker heartbeat succeeded'; END IF;

  v_error_caught := false;
  BEGIN
    PERFORM public.finish_receipts_sync(v_run2, true);
  EXCEPTION WHEN OTHERS THEN v_error_caught := true;
  END;
  IF NOT v_error_caught THEN RAISE EXCEPTION 'Stale worker completed'; END IF;
  RAISE NOTICE 'PASS 8: Lease recovery fences old run';

  PERFORM public.heartbeat_receipts_sync(v_run3, 1, 0, 0);
  PERFORM public.finish_receipts_sync(v_run3, true);
  SELECT last_completed_window_end INTO v_checkpoint
    FROM public.pos_sync_state WHERE business_id = v_business;
  IF v_checkpoint IS DISTINCT FROM v_end + interval '30 minutes' THEN
    RAISE EXCEPTION 'Recovered run checkpoint wrong';
  END IF;
  RAISE NOTICE 'PASS 9: Recovered run can complete';
  RAISE NOTICE 'ALL 9 SYNC COORDINATION TESTS PASSED (ROLLBACK NEXT)';
END;
$$;
ROLLBACK;
