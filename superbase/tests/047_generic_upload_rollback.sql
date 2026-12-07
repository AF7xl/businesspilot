BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','59dea102-3971-450b-993a-dd5ebae4e037',true);
DO $test$
DECLARE
 b uuid:='820ef2c6-b666-4dd6-a019-fd286523ed85';
 x jsonb; y jsonb; v_id uuid;
 cols jsonb:='["Client","Month","Hours"]';
 entries jsonb:='[["Client A","2026-11","8"],["Client B","2026-11",""],["Client C","2026-12","4"]]';
BEGIN
 x:=public.save_business_uploaded_dataset(b,'customer-work.xlsx','Sheet1',cols,entries);
 IF x->>'success'<>'true' OR x->>'already_saved'<>'false'
   OR x->>'row_count'<>'3' THEN
  RAISE EXCEPTION 'Initial import failed';
 END IF;
 v_id:=(x->>'dataset_id')::uuid;
 x:=public.save_business_uploaded_dataset(b,'same-file.csv','CSV file',cols,entries);
 IF x->>'already_saved'<>'true' OR (x->>'dataset_id')::uuid<>v_id THEN
  RAISE EXCEPTION 'Duplicate dataset was not detected';
 END IF;
 y:=public.get_business_uploaded_datasets(b);
 IF y->>'success'<>'true' OR jsonb_array_length(y->'datasets')<>1 OR
    y->'datasets'->0->'column_profile'->2->>'missing_rows'<>'1' OR
    jsonb_array_length(y->'datasets'->0->'sample')<>3 THEN
   RAISE EXCEPTION 'Data profile wrong';
 END IF;
 BEGIN
  PERFORM public.save_business_uploaded_dataset(b,'bad.csv','CSV file',cols,
    '[["Client D","2026-10","1"],["Client E","bad"]]'::jsonb);
  RAISE EXCEPTION 'FAIL_PARTIAL_ROW_ACCEPTED';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 BEGIN
  PERFORM public.save_business_uploaded_dataset(b,'formula.csv','CSV file',cols,
    '[["Client D","2026-10","=HYPERLINK(1)"]]'::jsonb);
  RAISE EXCEPTION 'FAIL_FORMULA_ACCEPTED';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 IF (SELECT count(*) FROM public.business_uploaded_datasets
   WHERE business_id=b)<>1 THEN
  RAISE EXCEPTION 'Invalid dataset was saved';
 END IF;
 x:=public.delete_business_uploaded_dataset(b,v_id);
 IF x->>'deleted'<>'true' OR
   EXISTS(SELECT 1 FROM public.business_uploaded_datasets WHERE id=v_id) OR
   (SELECT count(*) FROM public.business_upload_audit WHERE dataset_id=v_id)<>2 THEN
  RAISE EXCEPTION 'Delete or audit failed';
 END IF;
 RAISE NOTICE 'PASS owner import, dedup, quality profile, reject invalids, delete and audit';
END
$test$;
SELECT set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
DO $test$
BEGIN
 BEGIN
  PERFORM public.save_business_uploaded_dataset(
    '820ef2c6-b666-4dd6-a019-fd286523ed85',
    'cross-tenant.csv','CSV file','["A","B","C"]'::jsonb,
    '[["1","2","3"]]'::jsonb);
  RAISE EXCEPTION 'FAIL_CROSS_TENANT_WRITE';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 BEGIN
  PERFORM public.get_business_uploaded_datasets(
    '820ef2c6-b666-4dd6-a019-fd286523ed85');
  RAISE EXCEPTION 'FAIL_CROSS_TENANT_READ';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 RAISE NOTICE 'PASS tenant isolation';
END
$test$;
ROLLBACK;
SELECT (SELECT count(*) FROM public.business_uploaded_datasets) as datasets,
 (SELECT count(*) FROM public.business_upload_audit) as audit_events;