
-- BusinessPilot Step 11C-B
-- Test 005: Atomic sales import
--
-- Uses a synthetic receipt.
-- Runs under service_role.
-- Ends with ROLLBACK.
-- No permanent database changes.

BEGIN;

SET LOCAL ROLE service_role;

DO $$
DECLARE
    v_business_id UUID;
    v_receipt_number TEXT;

    v_receipt JSONB;
    v_updated JSONB;
    v_invalid JSONB;

    v_sale_id UUID;
    v_repeat_id UUID;

    v_count INTEGER;
    v_item_count INTEGER;
    v_payment_count INTEGER;

    v_total NUMERIC;
    v_price NUMERIC;

    v_failure_caught BOOLEAN := FALSE;
BEGIN
    -- Locate an existing test business.
    -- No business data will be modified.

    SELECT id
    INTO v_business_id
    FROM public.businesses
    ORDER BY created_at
    LIMIT 1;

    IF v_business_id IS NULL THEN
        RAISE EXCEPTION
            'No business exists for the test';
    END IF;

    -- Generate a unique synthetic receipt number.

    v_receipt_number :=
        'BP_TEST_11CB_' ||
        replace(
            gen_random_uuid()::text,
            '-',
            ''
        );

    -- ========================================
    -- TEST 1: Initial atomic import
    -- ========================================

    v_receipt := jsonb_build_object(
        'receipt_number', v_receipt_number,
        'receipt_type', 'SALE',
        'receipt_date', '2026-11-27T09:00:00Z',
        'total_money', 24,
        'total_tax', 0,
        'total_discount', 0,
        'line_items', jsonb_build_array(
            jsonb_build_object(
                'item_name', 'Test Coffee',
                'external_item_id', 'TEST-ITEM-001',
                'external_variant_id', 'TEST-VAR-001',
                'sku', 'COFFEE-001',
                'quantity', 1,
                'price', 12,
                'total_money', 12
            ),
            jsonb_build_object(
                'item_name', 'Test Tea',
                'external_item_id', 'TEST-ITEM-002',
                'external_variant_id', 'TEST-VAR-002',
                'sku', 'TEA-001',
                'quantity', 1,
                'price', 12,
                'total_money', 12
            )
        ),
        'payments', jsonb_build_array(
            jsonb_build_object(
                'payment_type_name', 'Cash',
                'amount', 24
            )
        )
    );

    v_sale_id :=
        public.save_pos_receipt_atomic(
            v_business_id,
            v_receipt
        );

    SELECT count(*)
    INTO v_item_count
    FROM public.pos_sale_items
    WHERE sale_id = v_sale_id;

    SELECT count(*)
    INTO v_payment_count
    FROM public.pos_sale_payments
    WHERE sale_id = v_sale_id;

    IF v_sale_id IS NULL
       OR v_item_count <> 2
       OR v_payment_count <> 1
    THEN
        RAISE EXCEPTION
            'TEST 1 FAILED: Initial receipt import';
    END IF;

    RAISE NOTICE
        'PASS 1: Receipt, items and payment saved';


    -- ========================================
    -- TEST 2: Repeated import is idempotent
    -- ========================================

    v_repeat_id :=
        public.save_pos_receipt_atomic(
            v_business_id,
            v_receipt
        );

    SELECT count(*)
    INTO v_count
    FROM public.pos_sales
    WHERE business_id = v_business_id
      AND external_receipt_number =
          v_receipt_number
      AND provider = 'loyverse';

    SELECT count(*)
    INTO v_item_count
    FROM public.pos_sale_items
    WHERE sale_id = v_sale_id;

    SELECT count(*)
    INTO v_payment_count
    FROM public.pos_sale_payments
    WHERE sale_id = v_sale_id;

    IF v_repeat_id IS DISTINCT FROM v_sale_id
       OR v_count <> 1
       OR v_item_count <> 2
       OR v_payment_count <> 1
    THEN
        RAISE EXCEPTION
            'TEST 2 FAILED: Duplicate import';
    END IF;

    RAISE NOTICE
        'PASS 2: Repeated import created no duplicates';


    -- ========================================
    -- TEST 3: Existing receipt updates
    -- ========================================

    v_updated := jsonb_set(
        v_receipt,
        '{line_items}',
        jsonb_build_array(
            jsonb_build_object(
                'item_name', 'Test Coffee',
                'external_item_id', 'TEST-ITEM-001',
                'external_variant_id', 'TEST-VAR-001',
                'sku', 'COFFEE-001',
                'quantity', 2,
                'price', 12,
                'total_money', 24
            )
        )
    );

    v_repeat_id :=
        public.save_pos_receipt_atomic(
            v_business_id,
            v_updated
        );

    SELECT count(*)
    INTO v_item_count
    FROM public.pos_sale_items
    WHERE sale_id = v_sale_id;

    SELECT quantity
    INTO v_total
    FROM public.pos_sale_items
    WHERE sale_id = v_sale_id
      AND line_index = 0;

    IF v_repeat_id IS DISTINCT FROM v_sale_id
       OR v_item_count <> 1
       OR v_total <> 2
    THEN
        RAISE EXCEPTION
            'TEST 3 FAILED: Receipt update';
    END IF;

    RAISE NOTICE
        'PASS 3: Receipt updated and old lines replaced';


    -- ========================================
    -- TEST 4: Failed import rolls back
    -- ========================================

    -- Change the parent amount so we can
    -- detect any partial update.
    -- Also provide a numeric line price
    -- that exceeds NUMERIC(18,4).

    v_invalid := jsonb_set(
        v_updated,
        '{total_money}',
        '99'::jsonb
    );

    v_invalid := jsonb_set(
        v_invalid,
        '{line_items,0,price}',
        '100000000000000000000000000000'::jsonb
    );

    -- This nested exception block acts
    -- as a PostgreSQL subtransaction.
    -- The failed function call's writes
    -- must be rolled back.

    BEGIN
        PERFORM public.save_pos_receipt_atomic(
            v_business_id,
            v_invalid
        );

    EXCEPTION WHEN OTHERS THEN
        v_failure_caught := TRUE;
    END;

    IF NOT v_failure_caught THEN
        RAISE EXCEPTION
            'TEST 4 FAILED: Invalid amount was accepted';
    END IF;

    -- Verify the previous valid parent
    -- and child records are unchanged.

    SELECT total_money
    INTO v_total
    FROM public.pos_sales
    WHERE id = v_sale_id;

    SELECT
        count(*),
        max(price)
    INTO
        v_item_count,
        v_price
    FROM public.pos_sale_items
    WHERE sale_id = v_sale_id;

    SELECT count(*)
    INTO v_payment_count
    FROM public.pos_sale_payments
    WHERE sale_id = v_sale_id;

    IF v_total IS DISTINCT FROM 24
       OR v_item_count <> 1
       OR v_price IS DISTINCT FROM 12
       OR v_payment_count <> 1
    THEN
        RAISE EXCEPTION
            'TEST 4 FAILED: Partial data modification';
    END IF;

    RAISE NOTICE
        'PASS 4: Failed import rolled back completely';

    RAISE NOTICE
        'ALL FOUR ATOMIC IMPORT TESTS PASSED';

END;
$$;

-- Roll back the entire test transaction.
-- No synthetic receipts or child rows remain.

ROLLBACK;
