-- Rollback-only test for the VAT preflight's within-file collision handling.
-- Run with a staging business; never persists synthetic accounting records.
BEGIN;
DO $test$
DECLARE
 v_business uuid;v_owner uuid;v_id text:='SYN-INFILE-'||substr(md5(random()::text),1,8);
 v_rows jsonb;v_preview jsonb;v_blocked boolean:=false;v_count int;
BEGIN
 SELECT id,owner_id INTO v_business,v_owner FROM public.businesses LIMIT 1;
 IF v_business IS NULL THEN RAISE EXCEPTION 'No staging test business'; END IF;
 PERFORM set_config('request.jwt.claim.sub',v_owner::text,true);
 v_rows:=jsonb_build_array(
   jsonb_build_object('external_id',v_id||'-1','date','2026-11-01',
    'category','Travel','vendor','Synthetic Merchant 058','description','A',
    'amount','105.0000','net_amount','100.0000',
    'vat_amount','5.0000','gross_amount','105.0000','currency','AED'),
   jsonb_build_object('external_id',v_id||'-2','date','2026-11-01',
    'category','Travel','vendor','Synthetic Merchant 058','description','B',
    'amount','105.0000','net_amount','100.0000',
    'vat_amount','5.0000','gross_amount','105.0000','currency','AED')
 );
 v_preview:=public.preview_business_vat_expense_import(
    v_business,v_rows,'gross');
 IF (v_preview->>'requires_manual_review')::boolean IS DISTINCT FROM true
    OR jsonb_array_length(v_preview->'possible_overlaps')<>1
    OR v_preview->'possible_overlaps'->0->>'code'<>'possible_within_file_overlap'
 THEN RAISE EXCEPTION 'In-file overlap not flagged %',v_preview;END IF;
 BEGIN
   PERFORM public.import_business_vat_expenses(
     v_business,gen_random_uuid(),'synthetic-058.csv',v_rows,'gross');
 EXCEPTION WHEN unique_violation THEN v_blocked:=true;
 END;
 IF NOT v_blocked THEN RAISE EXCEPTION 'Duplicate pair was posted';END IF;
 SELECT count(*) INTO v_count FROM public.business_expenses
 WHERE business_id=v_business AND external_id LIKE v_id||'%';
 IF v_count<>0 THEN RAISE EXCEPTION 'Batch did not roll back';END IF;
END $test$;
ROLLBACK;
