-- Milestone 2 reviewed VAT import, staging-only synthetic fixture.
-- Test separate fuel purchases and confirmed duplicate exclusion.
-- The enclosing transaction always rolls back all financial rows.
BEGIN;
DO $test$
DECLARE
 b uuid;u uuid;r jsonb;r_dup jsonb;d jsonb;
 result jsonb;again jsonb;batch uuid:=gen_random_uuid();
 batch_dup uuid:=gen_random_uuid();denied boolean:=false;count_rows int;
BEGIN
 SELECT id,owner_id INTO b,u FROM public.businesses LIMIT 1;
 IF b IS NULL THEN RAISE EXCEPTION 'Staging business required';END IF;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 r:=jsonb_build_array(
  jsonb_build_object('external_id','SYN-065-M','date','2026-10-10',
    'category','Fuel','vendor','Synthetic Fuel 065',
    'description','Morning petrol','amount','105.0000',
    'net_amount','100.0000','vat_amount','5.0000',
    'gross_amount','105.0000','currency','AED'),
  jsonb_build_object('external_id','SYN-065-E','date','2026-10-10',
    'category','Fuel','vendor','Synthetic Fuel 065',
    'description','Evening petrol','amount','105.0000',
    'net_amount','100.0000','vat_amount','5.0000',
    'gross_amount','105.0000','currency','AED')
 );
 BEGIN
  PERFORM public.import_business_vat_expenses_reviewed(
    b,batch,'synthetic-vat-065.csv',r,'gross');
 EXCEPTION WHEN unique_violation THEN denied:=true;
 END;
 IF NOT denied THEN RAISE EXCEPTION 'Evidence-free import allowed';END IF;
 d:=public.save_business_vat_overlap_decision(
  b,r,'gross',3,2,'separate_purchase',
  'Driver returned to the pump in the evening and has another receipt',
  'Separate receipts: morning-065 and evening-065');
 result:=public.import_business_vat_expenses_reviewed(
   b,batch,'synthetic-vat-065.csv',r,'gross');
 IF (result->>'imported')::int<>2 OR (result->>'excluded')::int<>0
   OR result->>'reconciled'<>'true'
 THEN RAISE EXCEPTION 'Two distinct purchases not posted: %',result;END IF;
 again:=public.import_business_vat_expenses_reviewed(
   b,batch,'synthetic-vat-065.csv',r,'gross');
 IF again->>'replayed'<>'true' OR again->>'reconciled'<>'true' THEN
   RAISE EXCEPTION 'Reviewed replay not idempotent: %',again;END IF;
 SELECT count(*) INTO count_rows FROM public.business_expense_tax_details t
 JOIN public.business_expenses e ON e.id=t.expense_id
 WHERE e.business_id=b
   AND e.external_id IN('SYN-065-M','SYN-065-E');
 IF count_rows<>2 THEN RAISE EXCEPTION 'Two tax details not saved';END IF;
 r_dup:=jsonb_build_array(
  jsonb_build_object('external_id','SYN-065-D1','date','2026-10-11',
    'category','Fuel','vendor','Synthetic Fuel 065',
    'description','Original copy','amount','105.0000',
    'net_amount','100.0000','vat_amount','5.0000',
    'gross_amount','105.0000','currency','AED'),
  jsonb_build_object('external_id','SYN-065-D2','date','2026-10-11',
    'category','Fuel','vendor','Synthetic Fuel 065',
    'description','Duplicate copy','amount','105.0000',
    'net_amount','100.0000','vat_amount','5.0000',
    'gross_amount','105.0000','currency','AED')
 );
 d:=public.save_business_vat_overlap_decision(
   b,r_dup,'gross',3,2,'confirmed_duplicate',
   'Matched both rows to the exact same supplier invoice receipt',NULL);
 result:=public.import_business_vat_expenses_reviewed(
   b,batch_dup,'duplicate-065.csv',r_dup,'gross');
 IF (result->>'imported')::int<>1 OR (result->>'excluded')::int<>1 THEN
  RAISE EXCEPTION 'Exclusion was not atomic: %',result;
 END IF;
 SELECT count(*) INTO count_rows FROM public.business_expenses e
 WHERE e.business_id=b AND e.external_id IN('SYN-065-D1','SYN-065-D2');
 IF count_rows<>1 THEN RAISE EXCEPTION 'Duplicate count inaccurate';END IF;
 IF (SELECT count(*) FROM public.business_vat_reconciled_batches a
 WHERE a.business_id=b AND a.batch_id IN(batch,batch_dup))<>2 THEN
   RAISE EXCEPTION 'Missing immutable approval audits';
 END IF;
 PERFORM set_config('request.jwt.claim.sub',
  '00000000-0000-4000-8000-000000000001',true);
 BEGIN
  PERFORM public.import_business_vat_expenses_reviewed(
    b,gen_random_uuid(),'unauthorized.csv',r,'gross');
  RAISE EXCEPTION 'Unauthorized VAT posting allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
END $test$;
ROLLBACK;
