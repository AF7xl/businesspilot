-- Feature 045: owner security, atomicity, batch replay and analytical isolation.
-- Execute on STAGING only. Outer transaction rolls back ALL synthetic rows.
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','59dea102-3971-450b-993a-dd5ebae4e037',true);

DO $case$
DECLARE
  b uuid:='820ef2c6-b666-4dd6-a019-fd286523ed85';
  batch uuid:='88888888-8888-4888-8888-888888888888';
  payload jsonb:='[{"external_id":"BP045-A","date":"2026-12-01","amount":"125.50","currency":"AED","category":"Materials","vendor":"Supplier","description":"Dry-run only"},{"external_id":"BP045-B","date":"2026-12-02","amount":"20","currency":"INR","category":"Travel","vendor":"","description":""}]';
  x jsonb;
BEGIN
  x:=public.import_business_expenses(b,batch,'bp045-tests.csv',payload);
  IF x->>'imported'<>'2' OR x->>'skipped'<>'0' OR x->>'replayed'<>'false' THEN
    RAISE EXCEPTION 'First import failed';
  END IF;
  x:=public.import_business_expenses(b,batch,'bp045-tests.csv',payload);
  IF x->>'replayed'<>'true' OR x->>'imported'<>'2' THEN
    RAISE EXCEPTION 'Batch replay was not idempotent';
  END IF;
  x:=public.import_business_expenses(
    b,'88888888-8888-4888-8888-888888888889','bp045-repeated.csv',payload);
  IF x->>'imported'<>'0' OR x->>'skipped'<>'2' THEN
    RAISE EXCEPTION 'Exact repeated receipt IDs were not skipped';
  END IF;
  BEGIN
    PERFORM public.import_business_expenses(
      b,'88888888-8888-4888-8888-888888888890','bp045-conflict.csv',
      '[{"external_id":"BP045-A","date":"2026-12-01","amount":"777","currency":"AED","category":"Materials"}]'::jsonb);
    RAISE EXCEPTION 'FAIL_CONFLICT_ACCEPTED';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;
  BEGIN
    PERFORM public.import_business_expenses(
      b,'88888888-8888-4888-8888-888888888891','bp045-bad.csv',
      '[{"external_id":"BP045-X","date":"2026-12-03","amount":"10","currency":"AED","category":"Office"},{"external_id":"BP045-Y","date":"2026-12-04","amount":"-50","currency":"AED","category":"Office"}]'::jsonb);
    RAISE EXCEPTION 'FAIL_INVALID_ACCEPTED';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;
  IF EXISTS (SELECT 1 FROM public.business_expenses
        WHERE business_id=b AND external_id='BP045-X') THEN
    RAISE EXCEPTION 'Invalid batch was partially inserted';
  END IF;
  x:=public.get_business_expense_insights(b);
  IF x->>'expense_count'<>'2'
    OR jsonb_array_length(x->'currency_totals')<>2
    OR EXISTS(SELECT 1 FROM jsonb_array_elements(x->'currency_totals') r
      WHERE (r->>'currency'='AED' AND (r->>'total')::numeric<>125.5)
      OR (r->>'currency'='INR' AND (r->>'total')::numeric<>20)) THEN
    RAISE EXCEPTION 'Multi-currency analytics failed';
  END IF;
END
$case$;

-- Confirm a user from another tenant cannot execute the owner-only RPC.
SELECT set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
DO $case$
BEGIN
  BEGIN
    PERFORM public.get_business_expense_insights(
      '820ef2c6-b666-4dd6-a019-fd286523ed85');
    RAISE EXCEPTION 'FAIL_CROSS_TENANT_INSIGHTS';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    PERFORM public.import_business_expenses(
      '820ef2c6-b666-4dd6-a019-fd286523ed85',
      gen_random_uuid(),'denied.csv',
      '[{"external_id":"denied","date":"2026-12-01","amount":"1","currency":"AED","category":"Other"}]'::jsonb);
    RAISE EXCEPTION 'FAIL_CROSS_TENANT_IMPORT';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END
$case$;
ROLLBACK;

-- Postcondition: all synthetic expenses and import logs must be absent.
SELECT (SELECT count(*) FROM public.business_expenses WHERE external_id LIKE 'BP045-%') AS synthetic_expense_rows,
(SELECT count(*) FROM public.business_expense_import_batches
 WHERE file_name LIKE 'bp045-%') AS synthetic_import_batches;
