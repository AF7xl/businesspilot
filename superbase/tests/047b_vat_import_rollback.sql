BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','59dea102-3971-450b-993a-dd5ebae4e037',true);
DO $test$
DECLARE
 b uuid:='820ef2c6-b666-4dd6-a019-fd286523ed85';
 batch uuid:='99999999-9999-4999-8999-999999999991';
 data jsonb:='[
 {"external_id":"VAT-TEST-001","date":"2026-02-10","amount":"133.5810","net_amount":"127.2200","vat_amount":"6.3610","gross_amount":"133.5810","currency":"AED","category":"PETROL","vendor":"10695","description":"Testing VAT"},
 {"external_id":"VAT-TEST-002","date":"2026-03-10","amount":"189.0000","net_amount":"180.0000","vat_amount":"9.0000","gross_amount":"189.0000","currency":"AED","category":"TOOLS","vendor":"SUPREME","description":"Testing VAT"}
 ]';
 x jsonb;
BEGIN
 x:=public.import_business_vat_expenses(b,batch,'test-vat.xlsx [Sheet1]',data,'gross');
 IF x->>'success'<>'true' OR x->>'imported'<>'2'
   OR x->>'vat_breakdown_saved'<>'true' THEN
    RAISE EXCEPTION 'First VAT import failed';
 END IF;
 x:=public.import_business_vat_expenses(b,batch,'test-vat.xlsx [Sheet1]',data,'gross');
 IF x->>'replayed'<>'true' OR x->>'skipped'<>'0' THEN
    RAISE EXCEPTION 'Idempotent replay failed';
 END IF;
 x:=public.get_business_vat_expense_summary(b);
 IF x->>'success'<>'true' OR jsonb_array_length(x->'totals')<>1 OR
    (x->'totals'->0->>'net_total')::numeric<>307.22 OR
    (x->'totals'->0->>'vat_total')::numeric<>15.361 OR
    (x->'totals'->0->>'gross_total')::numeric<>322.581 THEN
    RAISE EXCEPTION 'VAT totals are incorrect: %',x;
 END IF;
 BEGIN
  PERFORM public.import_business_vat_expenses(
    b,'99999999-9999-4999-8999-999999999992','bad-vat.xlsx',
    '[{"external_id":"VAT-TEST-003","date":"2026-02-10","amount":"50.0000","net_amount":"50","vat_amount":"5","gross_amount":"50.0000","currency":"AED","category":"Tools"}]'::jsonb,'gross');
  RAISE EXCEPTION 'FAIL_UNBALANCED_ACCEPTED';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 IF EXISTS(SELECT 1 FROM public.business_expenses WHERE external_id='VAT-TEST-003') THEN
  RAISE EXCEPTION 'Unbalanced import partially wrote records';
 END IF;
 BEGIN
  PERFORM public.import_business_vat_expenses(
     b,'99999999-9999-4999-8999-999999999993',
     'changed-vat.xlsx',jsonb_set(data,'{0,vat_amount}','"7.0000"'::jsonb),'gross');
  RAISE EXCEPTION 'FAIL_CHANGED_VAT_ACCEPTED';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 RAISE NOTICE 'PASS: VAT import, replay, totals and atomic rejection';
END
$test$;
SELECT set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
DO $test$
BEGIN
 BEGIN
  PERFORM public.get_business_vat_expense_summary(
    '820ef2c6-b666-4dd6-a019-fd286523ed85');
  RAISE EXCEPTION 'FAIL_CROSS_TENANT';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 RAISE NOTICE 'PASS tenant isolation';
END
$test$;
ROLLBACK;
SELECT (SELECT count(*) FROM public.business_expense_tax_details) AS vat_rows_after_test;