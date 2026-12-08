-- Rollback-only Milestone 2 staging tests. Never leaves test records behind.
-- Requires an existing staging business; run as migration/admin tester.
BEGIN;
DO $test$
DECLARE
 v_business uuid;v_owner uuid;v_dataset uuid;v_result jsonb;v_repeat jsonb;
 v_roles jsonb:='["identifier","money","description"]'::jsonb;
 v_payload jsonb:='[["E1","1,234.50","Rent"],["E1","1,234.50","Rent"],["E2","25,00","Travel"]]'::jsonb;
 v_count integer;v_denied boolean:=false;v_invalid boolean:=false;
BEGIN
 SELECT id,owner_id INTO v_business,v_owner FROM public.businesses LIMIT 1;
 IF v_business IS NULL THEN RAISE EXCEPTION 'No staging tenant'; END IF;
 INSERT INTO public.business_uploaded_datasets
  (business_id,uploaded_by,file_name,sheet_name,column_names,data_rows,
   column_profile,row_count,payload_hash)
 VALUES(v_business,v_owner,'synthetic-review-test.csv','CSV file',
   '["Expense ID","Expense Amount","Expense Category"]'::jsonb,
   v_payload,'[]'::jsonb,3,md5(random()::text))
 RETURNING id INTO v_dataset;
 PERFORM set_config('request.jwt.claim.sub',v_owner::text,true);
 v_result:=public.save_business_dataset_review(
   v_business,v_dataset,'expenses','dot',v_roles);
 IF v_result->>'success'<>'true'
    OR (v_result->>'accepted_rows')::int<>1
    OR (v_result->>'quarantined_rows')::int<>2
    OR (v_result->>'duplicate_rows')::int<>1 THEN
   RAISE EXCEPTION 'Numeric cleaning or duplicate review failed';
 END IF;
 v_repeat:=public.save_business_dataset_review(
   v_business,v_dataset,'expenses','dot',v_roles);
 IF v_repeat->>'already_reviewed'<>'true'
    OR v_repeat->>'review_id' <> v_result->>'review_id' THEN
   RAISE EXCEPTION 'Idempotency failed';
 END IF;
 SELECT count(*) INTO v_count FROM public.business_dataset_reviews
   WHERE dataset_id=v_dataset;
 IF v_count<>1 THEN RAISE EXCEPTION 'Extra review created';END IF;
 BEGIN
   PERFORM public.save_business_dataset_review(
     v_business,v_dataset,'expenses','dot','["money","money"]'::jsonb);
 EXCEPTION WHEN invalid_parameter_value THEN v_invalid:=true;
 END;
 IF NOT v_invalid THEN RAISE EXCEPTION 'Invalid mapping accepted';END IF;
 PERFORM set_config('request.jwt.claim.sub',
   '00000000-0000-4000-8000-000000000001',true);
 BEGIN
   PERFORM public.get_business_dataset_reviews(v_business);
 EXCEPTION WHEN insufficient_privilege THEN v_denied:=true;
 END;
 IF NOT v_denied THEN RAISE EXCEPTION 'Unauthorized review read succeeded';END IF;
END
$test$;
ROLLBACK;
