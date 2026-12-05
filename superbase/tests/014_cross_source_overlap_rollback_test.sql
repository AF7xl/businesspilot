-- BusinessPilot Step 11E-Z / Test 014
-- Run the ENTIRE file as postgres in one Supabase SQL Editor execution.
-- Checks access controls and calls the installed Migration 026 detector.
-- Inserts only synthetic source/transaction records inside a transaction;
-- every test row is removed by the final ROLLBACK.
BEGIN;

DO $security$
DECLARE
  f oid := to_regprocedure('public.find_cross_source_sales_overlap_candidates(uuid,integer)')::oid;
BEGIN
  IF f IS NULL THEN
    RAISE EXCEPTION 'FAIL: Migration 026 function is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = f AND NOT prosecdef) THEN
    RAISE EXCEPTION 'FAIL: Function must remain SECURITY INVOKER';
  END IF;
  IF NOT has_function_privilege('service_role',f,'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL: service_role lacks EXECUTE';
  END IF;
  IF has_function_privilege('anon',f,'EXECUTE')
     OR has_function_privilege('authenticated',f,'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL: public/client EXECUTE permission leaked';
  END IF;
  RAISE NOTICE 'PASS Test 014 permissions: invoker, backend-only EXECUTE';
END
$security$;

SET LOCAL ROLE service_role;

DO $test$
DECLARE
  b uuid;
  s1 uuid;
  s2 uuid;
  strong_left uuid;
  strong_right uuid;
  weak_left uuid;
  weak_right uuid;
  cancelled_id uuid;
  other_currency_id uuid;
  other_date_id uuid;
  other_type_id uuid;
  same_source_id uuid;
  same_source_id2 uuid;
  candidate_count int;
  reason text;
  returned_left uuid;
  returned_right uuid;
  initial_count bigint;
  final_count bigint;
  other_business_id uuid := gen_random_uuid();
BEGIN
  SELECT id INTO b FROM public.businesses ORDER BY id LIMIT 1;
  IF b IS NULL THEN
    RAISE EXCEPTION 'FAIL setup: create a test business before running Test 014';
  END IF;

  INSERT INTO public.business_data_sources
    (business_id,source_key,source_kind,provider,display_name,status)
  VALUES
    (b, 'spreadsheet:overlap-test-' || replace(gen_random_uuid()::text,'-',''),
        'spreadsheet',NULL,'Rollback overlap source A','active')
  RETURNING id INTO s1;

  INSERT INTO public.business_data_sources
    (business_id,source_key,source_kind,provider,display_name,status)
  VALUES
    (b, 'spreadsheet:overlap-test-' || replace(gen_random_uuid()::text,'-',''),
        'spreadsheet',NULL,'Rollback overlap source B','active')
  RETURNING id INTO s2;

  -- Same date/type/currency/amount AND same external ID => strong candidate.
  INSERT INTO public.business_sales_transactions
    (business_id,source_id,external_transaction_id,transaction_date,
     transaction_type,currency,total_amount,reporting_state,is_cancelled)
  VALUES
    (b,s1,'OVERLAP-SAME-ID',DATE '2097-08-16','SALE','AED',98765.4321,'pending_review',false)
  RETURNING id INTO strong_left;

  INSERT INTO public.business_sales_transactions
    (business_id,source_id,external_transaction_id,transaction_date,
     transaction_type,currency,total_amount,reporting_state,is_cancelled)
  VALUES
    (b,s2,'OVERLAP-SAME-ID',DATE '2097-08-16','SALE','AED',98765.4321,'approved',false)
  RETURNING id INTO strong_right;

  -- Same financial fields, DIFFERENT external IDs => weak/manual-review candidate.
  INSERT INTO public.business_sales_transactions
    (business_id,source_id,external_transaction_id,transaction_date,
     transaction_type,currency,total_amount,reporting_state,is_cancelled)
  VALUES
    (b,s1,'OVERLAP-LEFT-ID',DATE '2097-08-17','SALE','AED',87654.3210,'pending_review',false)
  RETURNING id INTO weak_left;

  INSERT INTO public.business_sales_transactions
    (business_id,source_id,external_transaction_id,transaction_date,
     transaction_type,currency,total_amount,reporting_state,is_cancelled)
  VALUES
    (b,s2,'OVERLAP-RIGHT-ID',DATE '2097-08-17','SALE','AED',87654.3210,'excluded',false)
  RETURNING id INTO weak_right;

  -- These must NOT produce overlap candidates: cancelled, currency, date, type,
  -- and an identical transaction from the SAME source.
  INSERT INTO public.business_sales_transactions
    (business_id,source_id,external_transaction_id,transaction_date,
     transaction_type,currency,total_amount,reporting_state,is_cancelled)
  VALUES
    (b,s2,'OVERLAP-CANCELLED',DATE '2097-08-16','SALE','AED',98765.4321,'pending_review',true)
  RETURNING id INTO cancelled_id;

  INSERT INTO public.business_sales_transactions
    (business_id,source_id,external_transaction_id,transaction_date,
     transaction_type,currency,total_amount,reporting_state,is_cancelled)
  VALUES
    (b,s2,'OVERLAP-USD',DATE '2097-08-16','SALE','USD',98765.4321,'pending_review',false)
  RETURNING id INTO other_currency_id;

  INSERT INTO public.business_sales_transactions
    (business_id,source_id,external_transaction_id,transaction_date,
     transaction_type,currency,total_amount,reporting_state,is_cancelled)
  VALUES
    (b,s2,'OVERLAP-OTHER-DATE',DATE '2097-08-18','SALE','AED',98765.4321,'pending_review',false)
  RETURNING id INTO other_date_id;

  INSERT INTO public.business_sales_transactions
    (business_id,source_id,external_transaction_id,transaction_date,
     transaction_type,currency,total_amount,reporting_state,is_cancelled)
  VALUES
    (b,s2,'OVERLAP-REFUND',DATE '2097-08-16','REFUND','AED',98765.4321,'pending_review',false)
  RETURNING id INTO other_type_id;

  INSERT INTO public.business_sales_transactions
    (business_id,source_id,external_transaction_id,transaction_date,
     transaction_type,currency,total_amount,reporting_state,is_cancelled)
  VALUES
    (b,s1,'OVERLAP-SAME-SOURCE',DATE '2097-08-19','SALE','AED',76543.2100,'pending_review',false)
  RETURNING id INTO same_source_id;

  INSERT INTO public.business_sales_transactions
    (business_id,source_id,external_transaction_id,transaction_date,
     transaction_type,currency,total_amount,reporting_state,is_cancelled)
  VALUES
    (b,s1,'OVERLAP-SAME-SOURCE-2',DATE '2097-08-19','SALE','AED',76543.2100,'pending_review',false)
  RETURNING id INTO same_source_id2;

  SELECT count(*) INTO initial_count FROM public.business_sales_transactions
    WHERE id IN (strong_left,strong_right,weak_left,weak_right,
                 cancelled_id,other_currency_id,other_date_id,other_type_id,same_source_id,same_source_id2);
  IF initial_count <> 10 THEN RAISE EXCEPTION 'FAIL: synthetic record setup'; END IF;

  SELECT count(*) INTO candidate_count
    FROM public.find_cross_source_sales_overlap_candidates(b,500) c
   WHERE c.left_transaction_id IN (strong_left,strong_right,weak_left,weak_right,
                                   cancelled_id,other_currency_id,other_date_id,other_type_id,same_source_id,same_source_id2)
      OR c.right_transaction_id IN (strong_left,strong_right,weak_left,weak_right,
                                    cancelled_id,other_currency_id,other_date_id,other_type_id,same_source_id,same_source_id2);
  IF candidate_count <> 2 THEN
    RAISE EXCEPTION 'FAIL: expected 2 synthetic candidate pairs, got %', candidate_count;
  END IF;

  SELECT c.match_reason INTO reason
    FROM public.find_cross_source_sales_overlap_candidates(b,500) c
   WHERE (c.left_transaction_id=strong_left AND c.right_transaction_id=strong_right)
      OR (c.left_transaction_id=strong_right AND c.right_transaction_id=strong_left);
  IF reason IS DISTINCT FROM 'same_external_id_and_financial_fields' THEN
    RAISE EXCEPTION 'FAIL: strong match classification = %',reason;
  END IF;

  SELECT c.match_reason INTO reason
    FROM public.find_cross_source_sales_overlap_candidates(b,500) c
   WHERE (c.left_transaction_id=weak_left AND c.right_transaction_id=weak_right)
      OR (c.left_transaction_id=weak_right AND c.right_transaction_id=weak_left);
  IF reason IS DISTINCT FROM 'same_date_type_currency_amount_review_required' THEN
    RAISE EXCEPTION 'FAIL: weak match classification = %',reason;
  END IF;

  -- Limits must be clamped, including a zero limit.
  SELECT count(*) INTO candidate_count
    FROM public.find_cross_source_sales_overlap_candidates(b,0);
  IF candidate_count <> 1 THEN
    RAISE EXCEPTION 'FAIL: limit=0 should clamp to 1, got %',candidate_count;
  END IF;

  SELECT c.left_transaction_id, c.right_transaction_id
    INTO returned_left, returned_right
    FROM public.find_cross_source_sales_overlap_candidates(b,1) c;
  IF NOT ((returned_left=strong_left AND returned_right=strong_right)
       OR (returned_left=strong_right AND returned_right=strong_left)) THEN
    RAISE EXCEPTION 'FAIL: strong match must rank before weak match';
  END IF;

  -- A different business ID must not reveal these records. No other business is modified.
  WHILE other_business_id = b LOOP
    other_business_id := gen_random_uuid();
  END LOOP;
  SELECT count(*) INTO candidate_count
    FROM public.find_cross_source_sales_overlap_candidates(other_business_id,500);
  IF candidate_count <> 0 THEN
    RAISE EXCEPTION 'FAIL: different business returned overlap candidates';
  END IF;

  SELECT count(*) INTO final_count FROM public.business_sales_transactions
    WHERE id IN (strong_left,strong_right,weak_left,weak_right,
                 cancelled_id,other_currency_id,other_date_id,other_type_id,same_source_id,same_source_id2);
  IF final_count <> initial_count THEN
    RAISE EXCEPTION 'FAIL: read-only detector changed transaction count';
  END IF;

  RAISE NOTICE 'PASS Test 014: overlap classification, filtering, source isolation, tenant scope, priority, limits, read-only';
END
$test$;

RESET ROLE;
ROLLBACK;
