-- Step 044C: STAGING-ONLY evidence check for actual customer-facing
-- Edge Function exclusion flow on 2026-12-05. READ ONLY.
-- Does not request or execute approval/exclusion.
DO $check$
DECLARE
  b uuid := '820ef2c6-b666-4dd6-a019-fd286523ed85';
  t uuid := '760d397d-3074-43a4-9f85-470e60423801';
  u uuid;
BEGIN
  SELECT owner_id INTO u FROM public.businesses WHERE id = b;
  IF u IS NULL THEN RAISE EXCEPTION 'Missing staging fixture business'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.business_sales_transactions
    WHERE id=t AND business_id=b AND reporting_state='excluded'
  ) THEN
    RAISE EXCEPTION 'Expected excluded staging record not found';
  END IF;
  IF (SELECT count(*) FROM public.business_sales_review_events
      WHERE business_id=b AND transaction_id=t
        AND previous_state='pending_review' AND new_state='excluded'
        AND actor_user_id=u
        AND created_at >= TIMESTAMPTZ '2026-12-05T13:50:00Z'
        AND created_at < TIMESTAMPTZ '2026-12-05T14:10:00Z') <> 1 THEN
    RAISE EXCEPTION 'Expected unique owner-authored exclusion audit absent';
  END IF;
  IF (SELECT count(*) FROM public.business_sales_transactions
      WHERE business_id=b AND reporting_state='pending_review') <> 1 THEN
    RAISE EXCEPTION 'Unexpected pending review count';
  END IF;
  IF (SELECT count(*) FROM public.business_sales_transactions
      WHERE business_id=b AND reporting_state='approved') <> 1 THEN
    RAISE EXCEPTION 'Unexpected approved review count';
  END IF;
  RAISE NOTICE 'PASS: actual staging exclusion has one owner audit event; review counts as expected';
END
$check$;

SELECT reporting_state, count(*) AS transaction_count
FROM public.business_sales_transactions
WHERE business_id='820ef2c6-b666-4dd6-a019-fd286523ed85'
GROUP BY reporting_state ORDER BY reporting_state;
