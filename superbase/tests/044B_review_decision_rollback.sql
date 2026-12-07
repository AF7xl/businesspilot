-- Step 044B — staging-only, rollback-isolated financial review verification.
-- Assumes staging fixture from 2026-11-30. Do NOT run in production.
-- The nested block forces a rollback using an exception; no review persists.
DO $test$
DECLARE
  b uuid := '820ef2c6-b666-4dd6-a019-fd286523ed85';
  u uuid := '59dea102-3971-450b-993a-dd5ebae4e037';
  t uuid := '3eb33235-43b1-4e82-94f0-e5204d2fe90e';
  cross_source uuid := '10c79918-40dd-4046-ba39-80ece1c3f78f';
  audit_baseline bigint;
  result jsonb;
BEGIN
  IF (SELECT reporting_state FROM public.business_sales_transactions
      WHERE id=t AND business_id=b) IS DISTINCT FROM 'pending_review' THEN
    RAISE EXCEPTION 'Staging fixture changed; abort test';
  END IF;
  SELECT count(*) INTO audit_baseline FROM public.business_sales_review_events
  WHERE business_id=b;

  -- Approval should atomically update transaction and append one audit entry.
  BEGIN
    result := public.decide_business_sales_transaction(
      b,t,u,'approved','Rollback-only successful approval verification');
    IF result->>'new_state' <> 'approved'
      OR result->>'audit_written' <> 'true'
      OR (SELECT reporting_state FROM public.business_sales_transactions WHERE id=t) <> 'approved'
      OR (SELECT count(*) FROM public.business_sales_review_events WHERE business_id=b) <> audit_baseline+1 THEN
      RAISE EXCEPTION 'Approval or audit assertion failed';
    END IF;
    BEGIN
      PERFORM public.decide_business_sales_transaction(
        b,t,u,'approved','A repeated review must always be rejected');
      RAISE EXCEPTION 'FAIL_REPLAY_ACCEPTED';
    EXCEPTION WHEN others THEN
      IF SQLERRM='FAIL_REPLAY_ACCEPTED' OR SQLERRM NOT LIKE 'Only pending_review%' THEN RAISE; END IF;
    END;
    RAISE EXCEPTION 'TEST_ROLLBACK';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'TEST_ROLLBACK' THEN RAISE; END IF;
  END;

  -- Exclusion should also atomically update and append one audit entry.
  BEGIN
    result := public.decide_business_sales_transaction(
      b,t,u,'excluded','Rollback-only successful exclusion verification');
    IF result->>'new_state' <> 'excluded'
      OR result->>'audit_written' <> 'true'
      OR (SELECT reporting_state FROM public.business_sales_transactions WHERE id=t) <> 'excluded'
      OR (SELECT count(*) FROM public.business_sales_review_events WHERE business_id=b) <> audit_baseline+1 THEN
      RAISE EXCEPTION 'Exclusion or audit assertion failed';
    END IF;
    RAISE EXCEPTION 'TEST_ROLLBACK';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'TEST_ROLLBACK' THEN RAISE; END IF;
  END;

  -- Insert a synthetic cross-source match only inside a rolled-back block.
  BEGIN
    INSERT INTO public.business_sales_transactions(
      business_id,source_id,external_transaction_id,transaction_date,
      transaction_type,currency,total_amount,reporting_state,is_cancelled)
    SELECT b,cross_source,
      'BP044B-TEMP-'||substr(gen_random_uuid()::text,1,8),
      transaction_date,transaction_type,currency,total_amount,'pending_review',false
    FROM public.business_sales_transactions WHERE id=t AND business_id=b;
    BEGIN
      PERFORM public.decide_business_sales_transaction(
        b,t,u,'approved','Cross-source matching sale should block approval');
      RAISE EXCEPTION 'FAIL_COLLISION_APPROVED';
    EXCEPTION WHEN others THEN
      IF SQLERRM='FAIL_COLLISION_APPROVED' OR SQLERRM NOT LIKE 'Cross-source candidate%' THEN RAISE; END IF;
    END;
    RAISE EXCEPTION 'TEST_ROLLBACK';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'TEST_ROLLBACK' THEN RAISE; END IF;
  END;

  -- Wrong owner is never allowed to decide on this business's transaction.
  BEGIN
    PERFORM public.decide_business_sales_transaction(
      b,t,'11111111-1111-4111-8111-111111111111'::uuid,
      'excluded','Other owner must always be rejected');
    RAISE EXCEPTION 'FAIL_OWNER_ACCEPTED';
  EXCEPTION WHEN others THEN
    IF SQLERRM='FAIL_OWNER_ACCEPTED' OR SQLERRM NOT LIKE 'Reviewer must be the business owner%' THEN RAISE; END IF;
  END;

  IF (SELECT reporting_state FROM public.business_sales_transactions
      WHERE id=t AND business_id=b) <> 'pending_review'
    OR (SELECT count(*) FROM public.business_sales_review_events
        WHERE business_id=b) <> audit_baseline
    OR EXISTS(SELECT 1 FROM public.business_sales_transactions
      WHERE business_id=b AND external_transaction_id LIKE 'BP044B-TEMP-%') THEN
    RAISE EXCEPTION 'Rollback invariant failed';
  END IF;
  RAISE NOTICE 'PASS 044B: review approve/exclude, audit, replay, cross-source and owner guards';
END
$test$;

-- Read-only post-test verification (execute separately if query tool only
-- displays the final statement's result).
SELECT reporting_state,count(*) AS transactions
FROM public.business_sales_transactions
WHERE business_id='820ef2c6-b666-4dd6-a019-fd286523ed85'
GROUP BY reporting_state ORDER BY reporting_state;
