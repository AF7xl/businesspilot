-- Milestone 2 VAT import safety. Run only in staging. Every synthetic
-- expense, tax record and batch is rolled back at the end of this script.
BEGIN;
DO $test$
DECLARE
  v_business uuid;v_owner uuid;v_batch uuid:=gen_random_uuid();
  v_id text:='test-vat-'||substr(md5(random()::text),1,12);
  v_rows jsonb;v_copy jsonb;v_result jsonb;v_preflight jsonb;
  v_blocked boolean:=false;v_denied boolean:=false;v_count int;
BEGIN
 SELECT id,owner_id INTO v_business,v_owner FROM public.businesses LIMIT 1;
 IF v_business IS NULL THEN RAISE EXCEPTION 'Need staging test business';END IF;
 v_rows:=jsonb_build_array(jsonb_build_object(
  'external_id',v_id,'date','2026-09-19','category','Travel',
  'vendor','Synthetic Vendor 057','description','Synthetic only',
  'amount','105.0000','net_amount','100.0000',
  'vat_amount','5.0000','gross_amount','105.0000','currency','AED'));
 PERFORM set_config('request.jwt.claim.sub',v_owner::text,true);
 v_preflight:=public.preview_business_vat_expense_import(v_business,v_rows,'gross');
 IF (v_preflight->>'new_rows')::int<>1 OR
    (v_preflight->>'requires_manual_review')::bool THEN
    RAISE EXCEPTION 'Unexpected preflight result %',v_preflight; END IF;
 v_result:=public.import_business_vat_expenses(
   v_business,v_batch,'synthetic-057.csv',v_rows,'gross');
 IF (v_result->>'imported')::int<>1 THEN
   RAISE EXCEPTION 'Synthetic import failed';END IF;
 v_result:=public.import_business_vat_expenses(
   v_business,v_batch,'synthetic-057.csv',v_rows,'gross');
 IF (v_result->>'replayed')::bool IS DISTINCT FROM true THEN
   RAISE EXCEPTION 'Batch replay duplicated expenses';END IF;
 v_preflight:=public.preview_business_vat_expense_import(v_business,v_rows,'gross');
 IF (v_preflight->>'already_posted')::int<>1 OR
   (v_preflight->>'requires_manual_review')::bool THEN
   RAISE EXCEPTION 'Same-source idempotency preflight failed';END IF;
 v_copy:=jsonb_set(v_rows,'{0,external_id}',to_jsonb(v_id||'-copy'));
 v_preflight:=public.preview_business_vat_expense_import(v_business,v_copy,'gross');
 IF jsonb_array_length(v_preflight->'possible_overlaps')<>1 THEN
   RAISE EXCEPTION 'Cross-file overlap was not detected'; END IF;
 BEGIN
   PERFORM public.import_business_vat_expenses(v_business,gen_random_uuid(),
      'other-file.csv',v_copy,'gross');
 EXCEPTION WHEN unique_violation THEN v_blocked:=true;
 END;
 IF NOT v_blocked THEN
   RAISE EXCEPTION 'Server accepted duplicate from another file';END IF;
 SELECT count(*) INTO v_count FROM public.business_expenses
   WHERE business_id=v_business AND external_id IN(v_id,v_id||'-copy');
 IF v_count<>1 THEN RAISE EXCEPTION 'Duplicate was posted';END IF;
 PERFORM set_config('request.jwt.claim.sub',
   '00000000-0000-4000-8000-000000000001',true);
 BEGIN
   PERFORM public.preview_business_vat_expense_import(v_business,v_rows,'gross');
 EXCEPTION WHEN insufficient_privilege THEN v_denied:=true;
 END;
 IF NOT v_denied THEN RAISE EXCEPTION 'Other user accessed preflight';END IF;
END $test$;
ROLLBACK;
