-- Step 044D read-only authorization and pagination tests.
-- STAGING FIXTURE ONLY. Role and claims are local to each transaction.
-- No financial write or permanent role change occurs.
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config(
  'request.jwt.claim.sub',
  '59dea102-3971-450b-993a-dd5ebae4e037',true
);

DO $checks$
DECLARE
  r jsonb;
BEGIN
  r := public.get_business_review_history(
    '820ef2c6-b666-4dd6-a019-fd286523ed85',20,0
  );
  IF r->>'success' <> 'true'
    OR r->>'read_only' <> 'true'
    OR r->>'database_writes' <> '0'
    OR jsonb_array_length(r->'rows') <> 3
    OR (SELECT count(*) FROM jsonb_array_elements(r->'rows') AS a
        WHERE a->>'reviewed_by_owner' <> 'true') <> 0 THEN
    RAISE EXCEPTION 'Owner history or audit assertion failed';
  END IF;

  r := public.get_business_review_history(
    '820ef2c6-b666-4dd6-a019-fd286523ed85',1,0
  );
  IF jsonb_array_length(r->'rows') <> 1
     OR r->>'more_available' <> 'true' THEN
    RAISE EXCEPTION 'History pagination assertion failed';
  END IF;

  BEGIN
    PERFORM public.get_business_review_history(
      '820ef2c6-b666-4dd6-a019-fd286523ed85',51,0
    );
    RAISE EXCEPTION 'FAIL_PAGE_LIMIT_ACCEPTED';
  EXCEPTION WHEN invalid_parameter_value THEN
    NULL;
  END;

  RAISE NOTICE 'PASS 044D owner history and pagination';
END
$checks$;
ROLLBACK;

BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config(
  'request.jwt.claim.sub',
  '11111111-1111-4111-8111-111111111111',true
);
DO $checks$
BEGIN
  BEGIN
    PERFORM public.get_business_review_history(
      '820ef2c6-b666-4dd6-a019-fd286523ed85',20,0
    );
    RAISE EXCEPTION 'FAIL_CROSS_TENANT_READ';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
  RAISE NOTICE 'PASS 044D other-user access denied';
END
$checks$;
ROLLBACK;

SELECT count(*) AS audit_events_after_tests
FROM public.business_sales_review_events;
