-- Staging-only authenticated-role VAT import authorization and atomic tax detail.
-- Requires existing test business; rollback prevents persistent financial edits.
BEGIN;
DO $setup$
DECLARE v_business uuid;v_owner uuid;
BEGIN
 SELECT id,owner_id INTO v_business,v_owner FROM public.businesses LIMIT 1;
 IF v_business IS NULL THEN RAISE EXCEPTION 'No staging business'; END IF;
 PERFORM set_config('test.bp_business',v_business::text,true);
 PERFORM set_config('request.jwt.claim.sub',v_owner::text,true);
END $setup$;
SET LOCAL ROLE authenticated;
DO $test$
DECLARE v_business uuid:=current_setting('test.bp_business')::uuid;
 v_id text:='SYN-ROLE-'||substr(md5(random()::text),1,10);
 v_rows jsonb;v_result jsonb;
BEGIN
 v_rows:=jsonb_build_array(jsonb_build_object(
   'external_id',v_id,'date','2026-10-31',
   'category','Travel','vendor','Synthetic 061',
   'description','staging transaction only',
   'amount','21.0000','net_amount','20.0000',
   'vat_amount','1.0000','gross_amount','21.0000','currency','AED'));
 v_result:=public.import_business_vat_expenses(
   v_business,gen_random_uuid(),'synthetic-auth-role.csv',v_rows,'gross');
 IF (v_result->>'imported')::int<>1 OR
    v_result->>'vat_breakdown_saved'<>'true' THEN
   RAISE EXCEPTION 'Authenticated role VAT import failed';
 END IF;
 IF (SELECT count(*) FROM public.business_expense_tax_details t
   JOIN public.business_expenses e ON e.id=t.expense_id
   WHERE e.business_id=v_business AND e.external_id=v_id)<>1 THEN
   RAISE EXCEPTION 'Atomic VAT details missing';
 END IF;
END $test$;
ROLLBACK;
