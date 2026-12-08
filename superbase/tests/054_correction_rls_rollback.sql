-- Safe, read-RLS and direct-write ACL regression (run on staging only).
-- Requires a seed owner/business. All inserted records roll back.
BEGIN;
DO $setup$
DECLARE v_business uuid;v_owner uuid;v_source uuid;v_review jsonb;v_done jsonb;
BEGIN
 SELECT id,owner_id INTO v_business,v_owner FROM public.businesses LIMIT 1;
 IF v_business IS NULL THEN RAISE EXCEPTION 'No test business'; END IF;
 INSERT INTO public.business_uploaded_datasets
 (business_id,uploaded_by,file_name,sheet_name,column_names,data_rows,
  column_profile,row_count,payload_hash)
 VALUES(v_business,v_owner,'rls-051-test.csv','CSV',
  '["Quotation No","Amount","Status"]'::jsonb,
  '[["Q1","100.00","Open"]]'::jsonb,
  '[]'::jsonb,1,md5(random()::text)) RETURNING id INTO v_source;
 PERFORM set_config('request.jwt.claim.sub',v_owner::text,true);
 v_review:=public.save_business_dataset_review(
  v_business,v_source,'quotations','dot','["identifier","money","status"]'::jsonb);
 v_done:=public.save_business_dataset_corrections(
  v_business,(v_review->>'review_id')::uuid,'[]'::jsonb);
 PERFORM set_config('test.bp_tenant',v_business::text,true);
END
$setup$;
SET LOCAL ROLE authenticated;
DO $owner$
BEGIN
 IF (SELECT count(*) FROM public.business_dataset_correction_batches
  WHERE business_id=current_setting('test.bp_tenant')::uuid)<>1 THEN
  RAISE EXCEPTION 'RLS owner cannot read own correction';
 END IF;
END
$owner$;
SELECT set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',true);
DO $other$
DECLARE blocked boolean:=false;
BEGIN
 IF (SELECT count(*) FROM public.business_dataset_correction_batches
  WHERE business_id=current_setting('test.bp_tenant')::uuid)<>0 THEN
  RAISE EXCEPTION 'RLS cross-tenant row exposure';
 END IF;
 BEGIN
  INSERT INTO public.business_dataset_correction_batches
   (business_id,review_id,reviewed_by,corrections,cleaned_rows,issues,
    accepted_rows,quarantined_rows,duplicate_rows,correction_hash)
  VALUES(current_setting('test.bp_tenant')::uuid,gen_random_uuid(),
    auth.uid(),'[]','[]','[]',0,0,0,md5(random()::text));
 EXCEPTION WHEN insufficient_privilege THEN blocked:=true;
 END;
 IF NOT blocked THEN RAISE EXCEPTION 'Authenticated direct insert allowed'; END IF;
END
$other$;
ROLLBACK;
