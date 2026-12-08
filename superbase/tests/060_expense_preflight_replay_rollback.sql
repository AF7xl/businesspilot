-- Safe staging-only regression for standard CSV expense preflight.
-- Existing business required. Synthetic records are rolled back.
BEGIN;
DO $test$
DECLARE
 v_business uuid;v_owner uuid;v_batch uuid:=gen_random_uuid();
 v_id text:='SYN060-'||substr(md5(random()::text),1,8);
 v_rows jsonb;v_copy jsonb;v_preview jsonb;v_result jsonb;
 v_blocked boolean:=false;v_count int;
BEGIN
 SELECT id,owner_id INTO v_business,v_owner FROM public.businesses LIMIT 1;
 IF v_business IS NULL THEN RAISE EXCEPTION 'No staging business'; END IF;
 PERFORM set_config('request.jwt.claim.sub',v_owner::text,true);
 v_rows:=jsonb_build_array(jsonb_build_object(
  'external_id',v_id,'date','2026-10-31','amount','100.0000',
  'currency','AED','category','Travel',
  'vendor','Synthetic Merchant 060','description','Synthetic only'));
 v_preview:=public.preview_business_expense_import(v_business,v_rows);
 IF (v_preview->>'new_rows')::int<>1 OR
    (v_preview->>'requires_manual_review')::bool THEN
  RAISE EXCEPTION 'Initial preflight failed';END IF;
 v_result:=public.import_business_expenses(
  v_business,v_batch,'synthetic060.csv',v_rows);
 IF (v_result->>'imported')::int<>1 THEN
  RAISE EXCEPTION 'First synthetic import failed'; END IF;
 v_result:=public.import_business_expenses(
  v_business,v_batch,'synthetic060.csv',v_rows);
 IF (v_result->>'replayed')::bool IS DISTINCT FROM true THEN
  RAISE EXCEPTION 'Batch replay was not idempotent'; END IF;
 v_copy:=jsonb_set(v_rows,'{0,external_id}',to_jsonb(v_id||'-copy'));
 v_preview:=public.preview_business_expense_import(v_business,v_copy);
 IF jsonb_array_length(v_preview->'possible_overlaps')<>1 THEN
  RAISE EXCEPTION 'Different ID with same transaction not detected';END IF;
 BEGIN
  PERFORM public.import_business_expenses(
    v_business,gen_random_uuid(),'other-source.csv',v_copy);
 EXCEPTION WHEN unique_violation THEN v_blocked:=true;
 END;
 IF NOT v_blocked THEN RAISE EXCEPTION 'Cross-file duplicate was posted';END IF;
 SELECT count(*) INTO v_count FROM public.business_expenses
 WHERE business_id=v_business AND external_id IN(v_id,v_id||'-copy');
 IF v_count<>1 THEN RAISE EXCEPTION 'Extra expense was posted';END IF;
END $test$;
ROLLBACK;
