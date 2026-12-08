-- Guard against locale inversion before new VAT posting. Staging only.
-- All generated synthetic data is inside a rollback transaction.
BEGIN;
DO $test$
DECLARE b uuid;u uuid;raw jsonb:='[]'::jsonb;candidate jsonb;
 i int;d text;rejected boolean:=false;ok jsonb;
BEGIN
 SELECT id,owner_id INTO b,u FROM public.businesses LIMIT 1;
 IF b IS NULL THEN RAISE EXCEPTION 'Staging business required';END IF;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 FOR i IN 1..40 LOOP
  d:=format('2026-%s-10',lpad((((i-1)%8)+2)::text,2,'0'));
  raw:=raw||jsonb_build_array(jsonb_build_object(
   'external_id','SYN066-'||i,'date',d,'currency','AED',
   'category','Fuel','vendor','Synthetic-'||i,'description','Staging only',
   'amount','105.0000','net_amount','100.0000',
   'vat_amount','5.0000','gross_amount','105.0000'));
 END LOOP;
 BEGIN
  PERFORM public.preview_business_vat_expense_import(b,raw,'gross');
 EXCEPTION WHEN invalid_parameter_value THEN rejected:=true;
 END;
 IF NOT rejected THEN RAISE EXCEPTION 'Inverted dates incorrectly permitted';END IF;
 raw:='[]'::jsonb;
 FOR i IN 1..40 LOOP
  raw:=raw||jsonb_build_array(jsonb_build_object(
   'external_id','SYN066-good-'||i,
   'date',format('2026-10-%s',lpad((((i-1)%31)+1)::text,2,'0')),
   'currency','AED','category','Fuel','vendor','Synthetic-good-'||i,
   'description','Staging only','amount','105.0000',
   'net_amount','100.0000','vat_amount','5.0000','gross_amount','105.0000'));
 END LOOP;
 ok:=public.preview_business_vat_expense_import(b,raw,'gross');
 IF ok->>'success'<>'true' THEN
  RAISE EXCEPTION 'Valid October file incorrectly rejected';
 END IF;
END $test$;
ROLLBACK;
