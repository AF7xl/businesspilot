-- BusinessPilot Test 017: migration 030 reconciliation decisions
-- Run the COMPLETE script as postgres in Supabase SQL Editor.
-- ALL changes are inside an explicit transaction ending in ROLLBACK.
-- Prerequisite: one business with one pending-review Loyverse and one pending-review CSV transaction.
BEGIN;

DO $test$
DECLARE
  v_biz uuid;
  v_owner uuid;
  v_pos uuid;
  v_csv uuid;
  v_pos_source uuid;
  v_csv_source uuid;
  v_pos_row public.business_sales_transactions%ROWTYPE;
  v_events_before bigint;
  v_pos_state text;
  v_csv_state text;
  v_audit_id uuid;
  v_result jsonb;
  v_blocked boolean;
  v_error text;
  v_dummy_business uuid := gen_random_uuid();
  v_func regprocedure := to_regprocedure('public.decide_business_sales_transaction(uuid,uuid,uuid,text,text)');
BEGIN
  -- Permissions and security mode are part of the contract, not only data behavior.
  IF v_func IS NULL THEN
    RAISE EXCEPTION 'FAIL: Migration 030 decision function is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid=v_func::oid AND prosecdef=false) THEN
    RAISE EXCEPTION 'FAIL: Decision function is not SECURITY INVOKER';
  END IF;
  IF NOT has_function_privilege('service_role',v_func,'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL: service_role has no EXECUTE';
  END IF;
  IF has_function_privilege('anon',v_func,'EXECUTE') OR
     has_function_privilege('authenticated',v_func,'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL: client role can execute decision function';
  END IF;
  IF has_table_privilege('authenticated','public.business_sales_review_events','INSERT') OR
     has_table_privilege('anon','public.business_sales_review_events','SELECT') THEN
    RAISE EXCEPTION 'FAIL: review audit table is exposed to client roles';
  END IF;
  RAISE NOTICE 'PASS: backend-only EXECUTE and audit permissions';

  -- Use ONLY the existing verified test business; do not fabricate a business owner.
  SELECT t.business_id, b.owner_id INTO v_biz,v_owner
  FROM public.business_sales_transactions t
  JOIN public.businesses b ON b.id=t.business_id
  JOIN public.business_data_sources s ON s.id=t.source_id AND s.business_id=t.business_id
  WHERE s.provider='loyverse' AND t.reporting_state='pending_review'
    AND t.transaction_type='SALE' AND t.is_cancelled=false
    AND EXISTS (
      SELECT 1 FROM public.business_sales_transactions c
      JOIN public.business_data_sources cs ON cs.id=c.source_id AND cs.business_id=c.business_id
      WHERE c.business_id=t.business_id AND c.reporting_state='pending_review'
        AND cs.source_kind='spreadsheet' AND c.transaction_type='SALE' AND c.is_cancelled=false
    )
  ORDER BY t.created_at,t.id LIMIT 1;
  IF v_biz IS NULL OR v_owner IS NULL THEN
    RAISE EXCEPTION 'FAIL: no business with an owner and both pending Loyverse + CSV sale found';
  END IF;
  SELECT t.id,t.source_id INTO v_pos,v_pos_source
  FROM public.business_sales_transactions t
  JOIN public.business_data_sources s ON s.id=t.source_id AND s.business_id=t.business_id
  WHERE t.business_id=v_biz AND s.provider='loyverse'
    AND t.reporting_state='pending_review' AND t.transaction_type='SALE' AND t.is_cancelled=false
  ORDER BY t.created_at,t.id LIMIT 1;
  SELECT t.id,t.source_id INTO v_csv,v_csv_source
  FROM public.business_sales_transactions t
  JOIN public.business_data_sources s ON s.id=t.source_id AND s.business_id=t.business_id
  WHERE t.business_id=v_biz AND s.source_kind='spreadsheet'
    AND t.reporting_state='pending_review' AND t.transaction_type='SALE' AND t.is_cancelled=false
  ORDER BY t.created_at,t.id LIMIT 1;
  IF v_pos IS NULL OR v_csv IS NULL OR v_pos_source=v_csv_source THEN
    RAISE EXCEPTION 'FAIL: required distinct-source transactions not found';
  END IF;
  SELECT * INTO v_pos_row FROM public.business_sales_transactions WHERE id=v_pos;
  SELECT count(*) INTO v_events_before FROM public.business_sales_review_events WHERE business_id=v_biz;

  -- A forged reviewer should not be able to approve the selected transaction.
  v_blocked := false;
  BEGIN
    PERFORM public.decide_business_sales_transaction(v_biz,v_pos,gen_random_uuid(),'approved','Attempt using an unverified actor');
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
    IF position('Reviewer must be the business owner' in v_error)>0 THEN v_blocked := true; ELSE RAISE; END IF;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'FAIL: unauthorized actor was accepted'; END IF;
  RAISE NOTICE 'PASS: unauthorized actor rejected';

  -- A mismatched business must never approve a record in this business.
  v_blocked := false;
  BEGIN
    PERFORM public.decide_business_sales_transaction(v_dummy_business,v_pos,v_owner,'approved','Attempt with wrong business identifier');
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
    IF position('Reviewer must be the business owner' in v_error)>0 THEN v_blocked := true; ELSE RAISE; END IF;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'FAIL: wrong business was accepted'; END IF;
  RAISE NOTICE 'PASS: cross-business request rejected';

  -- The business owner cannot submit an unreasoned decision.
  v_blocked := false;
  BEGIN
    PERFORM public.decide_business_sales_transaction(v_biz,v_pos,v_owner,'approved','short');
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
    IF position('12 to 1000 character' in v_error)>0 THEN v_blocked := true; ELSE RAISE; END IF;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'FAIL: invalid reason was accepted'; END IF;
  RAISE NOTICE 'PASS: decision requires an adequate reason';

  -- Synthesize a candidate overlap by temporarily changing one test CSV sale
  -- to match the selected POS sale. This change is rolled back at the end.
  UPDATE public.business_sales_transactions
  SET transaction_date=v_pos_row.transaction_date,
      transaction_type=v_pos_row.transaction_type,
      currency=v_pos_row.currency,
      total_amount=v_pos_row.total_amount,
      is_cancelled=false
  WHERE business_id=v_biz AND id=v_csv;

  v_blocked := false;
  BEGIN
    PERFORM public.decide_business_sales_transaction(v_biz,v_pos,v_owner,'approved','Approved after checking sale receipt evidence');
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
    IF position('Cross-source candidate exists' in v_error)>0 THEN v_blocked := true; ELSE RAISE; END IF;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'FAIL: approval bypassed cross-source candidate guard'; END IF;
  RAISE NOTICE 'PASS: unresolved cross-source overlap blocks approval';

  -- Explicitly exclude the synthetic overlapping CSV record first.
  SELECT public.decide_business_sales_transaction(
    v_biz,v_csv,v_owner,'excluded',
    'Exclude this synthetic CSV candidate after reviewing the matching POS sale'
  ) INTO v_result;
  IF v_result->>'success' <> 'true' OR v_result->>'new_state' <> 'excluded'
     OR v_result->>'audit_written' <> 'true' THEN
    RAISE EXCEPTION 'FAIL: exclusion returned unexpected result %',v_result;
  END IF;
  -- Once the conflicting CSV row is excluded, approving the POS sale is allowed.
  SELECT public.decide_business_sales_transaction(
    v_biz,v_pos,v_owner,'approved',
    'Approve this POS transaction after review and exclusion of its candidate'
  ) INTO v_result;
  IF v_result->>'success' <> 'true' OR v_result->>'new_state' <> 'approved'
     OR v_result->>'audit_written' <> 'true' THEN
    RAISE EXCEPTION 'FAIL: approval returned unexpected result %',v_result;
  END IF;

  SELECT reporting_state INTO v_pos_state FROM public.business_sales_transactions WHERE id=v_pos;
  SELECT reporting_state INTO v_csv_state FROM public.business_sales_transactions WHERE id=v_csv;
  IF v_pos_state <> 'approved' OR v_csv_state <> 'excluded' THEN
    RAISE EXCEPTION 'FAIL: decision states not persisted in transaction';
  END IF;
  IF (SELECT count(*) FROM public.business_sales_review_events WHERE business_id=v_biz)
      <> v_events_before + 2 THEN
    RAISE EXCEPTION 'FAIL: expected exactly two appended audit events';
  END IF;
  IF (SELECT count(*) FROM public.business_sales_review_events
      WHERE business_id=v_biz AND actor_user_id=v_owner
        AND previous_state='pending_review'
        AND ((transaction_id=v_csv AND new_state='excluded') OR
             (transaction_id=v_pos AND new_state='approved')))
       <> 2 THEN
    RAISE EXCEPTION 'FAIL: incorrect audit event actor or state';
  END IF;
  RAISE NOTICE 'PASS: exclusion + approval committed atomically with correct audit events (test-only)';

  -- Cannot apply a second decision to an already reviewed transaction.
  v_blocked := false;
  BEGIN
    PERFORM public.decide_business_sales_transaction(v_biz,v_pos,v_owner,'approved','Attempt to approve the same record again');
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
    IF position('Only pending_review' in v_error)>0 THEN v_blocked := true; ELSE RAISE; END IF;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'FAIL: repeated decision was allowed'; END IF;
  RAISE NOTICE 'PASS: repeat decision rejected';

  -- Append-only audit events cannot be edited or deleted.
  SELECT id INTO v_audit_id FROM public.business_sales_review_events
  WHERE business_id=v_biz AND transaction_id=v_pos ORDER BY created_at DESC LIMIT 1;
  v_blocked := false;
  BEGIN
    UPDATE public.business_sales_review_events SET reason='Attempted audit rewrite' WHERE id=v_audit_id;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
    IF position('append-only' in v_error)>0 THEN v_blocked := true; ELSE RAISE; END IF;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'FAIL: audit update was allowed'; END IF;
  v_blocked := false;
  BEGIN
    DELETE FROM public.business_sales_review_events WHERE id=v_audit_id;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
    IF position('append-only' in v_error)>0 THEN v_blocked := true; ELSE RAISE; END IF;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'FAIL: audit delete was allowed'; END IF;
  RAISE NOTICE 'PASS: audit events are append-only';
  RAISE NOTICE 'PASS Test 017: all checks completed; outer transaction will ROLLBACK';
END
$test$;

-- All synthetic edits, review decisions, and audit inserts above are reverted.
ROLLBACK;
