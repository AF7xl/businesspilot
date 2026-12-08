-- Verification for migrations 051 + 052, safe for repeat runs.
-- Executes in a transaction and rolls back every synthetic record.
BEGIN;
DO $test$
DECLARE
 v_business uuid;v_owner uuid;v_dataset uuid;v_review jsonb;v_result jsonb;
 v_again jsonb;v_detail jsonb;v_denied boolean:=false;v_invalid boolean:=false;
BEGIN
 SELECT id,owner_id INTO v_business,v_owner FROM public.businesses LIMIT 1;
 IF v_business IS NULL THEN RAISE EXCEPTION 'No staging business'; END IF;
 INSERT INTO public.business_uploaded_datasets
  (business_id,uploaded_by,file_name,sheet_name,column_names,data_rows,
   column_profile,row_count,payload_hash)
 VALUES(v_business,v_owner,'synthetic-052.csv','CSV file',
   '["Quotation No","Quotation Amount","Status"]'::jsonb,
   '[["Q1","1.234,50","Open"],["Q2","25,00","Closed"]]'::jsonb,
   '[]'::jsonb,2,md5(random()::text)) RETURNING id INTO v_dataset;
 PERFORM set_config('request.jwt.claim.sub',v_owner::text,true);
 v_review:=public.save_business_dataset_review(
  v_business,v_dataset,'quotations','comma',
  '["identifier","money","status"]'::jsonb);
 IF (v_review->>'quarantined_rows')::int<>0 THEN
  RAISE EXCEPTION 'Source comma decimals did not pass';
 END IF;
 v_result:=public.save_business_dataset_corrections(
  v_business,(v_review->>'review_id')::uuid,'[]'::jsonb);
 v_detail:=public.get_business_dataset_review_detail(
  v_business,(v_review->>'review_id')::uuid);
 IF v_detail->'rows'->0->'values'->>1 <> '1234.50'
    OR v_detail->'rows'->1->'values'->>1 <> '25.00' THEN
  RAISE EXCEPTION 'Decimal corruption during correction replay';
 END IF;
 v_again:=public.save_business_dataset_corrections(
  v_business,(v_review->>'review_id')::uuid,'[]'::jsonb);
 IF v_again->>'already_saved'<>'true'
    OR v_result->>'correction_id' <> v_again->>'correction_id' THEN
  RAISE EXCEPTION 'Correction idempotency failed';
 END IF;
 BEGIN
  PERFORM public.save_business_dataset_corrections(
   v_business,(v_review->>'review_id')::uuid,
   '[{"row":2,"column":1,"value":"2,00"},{"row":2,"column":1,"value":"2,00"}]'::jsonb);
 EXCEPTION WHEN invalid_parameter_value THEN v_invalid:=true;
 END;
 IF NOT v_invalid THEN RAISE EXCEPTION 'Duplicate correction accepted'; END IF;
 PERFORM set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',true);
 BEGIN
  PERFORM public.save_business_dataset_corrections(
   v_business,(v_review->>'review_id')::uuid,'[]'::jsonb);
 EXCEPTION WHEN insufficient_privilege THEN v_denied:=true;
 END;
 IF NOT v_denied THEN RAISE EXCEPTION 'Cross-user correction was allowed'; END IF;
END
$test$;
ROLLBACK;
