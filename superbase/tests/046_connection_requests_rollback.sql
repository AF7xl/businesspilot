-- STAGING ONLY: read/write regression runs in a transaction and rolls back.
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',
  '59dea102-3971-450b-993a-dd5ebae4e037',true);
DO $test$
DECLARE
 b uuid:='820ef2c6-b666-4dd6-a019-fd286523ed85';
 r jsonb;
BEGIN
 r:=public.request_business_integration(b,'zoho_books',NULL);
 IF r->>'success'<>'true' OR r->>'already_requested'<>'false' THEN
  RAISE EXCEPTION 'New integration request failed';
 END IF;
 r:=public.request_business_integration(b,'zoho_books',NULL);
 IF r->>'already_requested'<>'true' THEN
  RAISE EXCEPTION 'Repeated request not deduplicated';
 END IF;
 BEGIN
  PERFORM public.request_business_integration(b,'other','Here is my API key');
  RAISE EXCEPTION 'FAIL_CREDENTIAL_INPUT_ALLOWED';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 IF (SELECT count(*) FROM public.business_integration_requests
     WHERE business_id=b AND provider_code='zoho_books')<>1 THEN
  RAISE EXCEPTION 'Unexpected request count';
 END IF;
 PERFORM public.request_business_integration(b,'quickbooks',NULL);
 PERFORM public.request_business_integration(b,'xero',NULL);
 PERFORM public.request_business_integration(b,'shopify',NULL);
 PERFORM public.request_business_integration(b,'square',NULL);
 BEGIN
  PERFORM public.request_business_integration(b,'foodics',NULL);
  RAISE EXCEPTION 'FAIL_RATE_LIMIT';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 RAISE NOTICE 'PASS: owner request, idempotency, credentials rejection, daily limit';
END
$test$;
SELECT set_config('request.jwt.claim.sub',
  '11111111-1111-4111-8111-111111111111',true);
DO $test$
BEGIN
 BEGIN
  PERFORM public.request_business_integration(
    '820ef2c6-b666-4dd6-a019-fd286523ed85','xero',NULL);
  RAISE EXCEPTION 'FAIL_CROSS_TENANT_REQUEST';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 RAISE NOTICE 'PASS: other-user request denied';
END
$test$;
ROLLBACK;
SELECT count(*) as remaining_requests
FROM public.business_integration_requests;