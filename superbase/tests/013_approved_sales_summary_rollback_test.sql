-- BusinessPilot Step 11E-Y / Test 013 (corrected)
-- Run the COMPLETE script in one Supabase SQL Editor execution as postgres.
-- Tests the actual installed function with rollback-only synthetic data.
-- No temp tables, no session settings, no permanent data changes.
BEGIN;
SET LOCAL ROLE service_role;

DO $test$
DECLARE
    b uuid;
    s uuid;
    before_summary jsonb;
    after_summary jsonb;
    old_aed jsonb;
    new_aed jsonb;
    old_usd jsonb;
    new_usd jsonb;
    other_changed integer;
BEGIN
    SELECT id INTO b FROM public.businesses ORDER BY id LIMIT 1;
    IF b IS NULL THEN
        RAISE EXCEPTION 'TEST SETUP: no business found';
    END IF;

    -- Snapshot summary inside this DO block, avoiding temporary table lifetime.
    SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.currency), '[]'::jsonb)
      INTO before_summary
      FROM public.get_approved_sales_summary(b) AS x;

    INSERT INTO public.business_data_sources
       (business_id, source_key, source_kind, provider, display_name, status)
    VALUES
       (b, 'spreadsheet:summary-test-' || replace(gen_random_uuid()::text,'-',''),
        'spreadsheet', NULL, 'Rollback-only reporting test', 'active')
    RETURNING id INTO s;

    INSERT INTO public.business_sales_transactions
       (business_id, source_id, external_transaction_id, transaction_date,
        transaction_type, currency, total_amount, reporting_state, is_cancelled)
    VALUES
       (b,s,'SUM-AED-SALE',current_date,'SALE','AED',100,'approved',false),
       (b,s,'SUM-AED-REFUND',current_date,'REFUND','AED',20,'approved',false),
       (b,s,'SUM-AED-PENDING',current_date,'SALE','AED',500,'pending_review',false),
       (b,s,'SUM-AED-EXCLUDED',current_date,'SALE','AED',700,'excluded',false),
       (b,s,'SUM-AED-CANCELLED',current_date,'SALE','AED',900,'approved',true),
       (b,s,'SUM-USD-SALE',current_date,'SALE','USD',50,'approved',false);

    SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.currency), '[]'::jsonb)
      INTO after_summary
      FROM public.get_approved_sales_summary(b) AS x;

    SELECT value INTO old_aed FROM jsonb_array_elements(before_summary) WHERE value->>'currency'='AED';
    SELECT value INTO new_aed FROM jsonb_array_elements(after_summary) WHERE value->>'currency'='AED';
    SELECT value INTO old_usd FROM jsonb_array_elements(before_summary) WHERE value->>'currency'='USD';
    SELECT value INTO new_usd FROM jsonb_array_elements(after_summary) WHERE value->>'currency'='USD';

    IF new_aed IS NULL OR new_usd IS NULL THEN
        RAISE EXCEPTION 'FAIL: AED or USD group missing after test inserts';
    END IF;

    IF (new_aed->>'sale_count')::numeric <> coalesce((old_aed->>'sale_count')::numeric,0)+1
       OR (new_aed->>'refund_count')::numeric <> coalesce((old_aed->>'refund_count')::numeric,0)+1
       OR (new_aed->>'gross_sales')::numeric <> coalesce((old_aed->>'gross_sales')::numeric,0)+100
       OR (new_aed->>'refund_amount')::numeric <> coalesce((old_aed->>'refund_amount')::numeric,0)+20
       OR (new_aed->>'net_sales')::numeric <> coalesce((old_aed->>'net_sales')::numeric,0)+80 THEN
        RAISE EXCEPTION 'FAIL: AED aggregation wrong. Before %, after %', old_aed, new_aed;
    END IF;

    IF (new_usd->>'sale_count')::numeric <> coalesce((old_usd->>'sale_count')::numeric,0)+1
       OR (new_usd->>'refund_count')::numeric <> coalesce((old_usd->>'refund_count')::numeric,0)
       OR (new_usd->>'gross_sales')::numeric <> coalesce((old_usd->>'gross_sales')::numeric,0)+50
       OR (new_usd->>'refund_amount')::numeric <> coalesce((old_usd->>'refund_amount')::numeric,0)
       OR (new_usd->>'net_sales')::numeric <> coalesce((old_usd->>'net_sales')::numeric,0)+50 THEN
        RAISE EXCEPTION 'FAIL: USD aggregation wrong. Before %, after %', old_usd, new_usd;
    END IF;

    -- Check all other currencies are unchanged and none disappeared.
    SELECT count(*) INTO other_changed
    FROM (
        SELECT value AS rowdata FROM jsonb_array_elements(before_summary)
        WHERE value->>'currency' NOT IN ('AED','USD')
        EXCEPT
        SELECT value AS rowdata FROM jsonb_array_elements(after_summary)
        WHERE value->>'currency' NOT IN ('AED','USD')
    ) AS changes;
    IF other_changed <> 0 THEN
        RAISE EXCEPTION 'FAIL: existing unrelated currency group changed/disappeared';
    END IF;

    SELECT count(*) INTO other_changed
    FROM (
        SELECT value AS rowdata FROM jsonb_array_elements(after_summary)
        WHERE value->>'currency' NOT IN ('AED','USD')
        EXCEPT
        SELECT value AS rowdata FROM jsonb_array_elements(before_summary)
        WHERE value->>'currency' NOT IN ('AED','USD')
    ) AS changes;
    IF other_changed <> 0 THEN
        RAISE EXCEPTION 'FAIL: unexpected unrelated currency group appeared';
    END IF;

    RAISE NOTICE 'PASS Test 013: approved sales/refunds, pending/excluded/cancelled filtering, currency isolation';
END
$test$;

RESET ROLE;
ROLLBACK;
