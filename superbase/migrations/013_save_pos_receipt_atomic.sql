
-- BusinessPilot Migration 013
-- Atomic, idempotent sales receipt import
--
-- Input: one normalized receipt from a trusted backend
-- Writes: pos_sales, pos_sale_items, pos_sale_payments
-- Permissions: service_role only
-- Does not call Loyverse or expose customer details

BEGIN;

CREATE OR REPLACE FUNCTION public.save_pos_receipt_atomic(
    p_business_id UUID,
    p_receipt JSONB
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    v_number TEXT;
    v_type TEXT;
    v_items JSONB;
    v_payments JSONB;

    v_sale_id UUID;
    v_item JSONB;
    v_payment JSONB;

    v_index INTEGER;
BEGIN
    -- 1. Validate the request.

    IF p_business_id IS NULL
       OR p_receipt IS NULL
       OR jsonb_typeof(p_receipt) IS DISTINCT FROM 'object'
    THEN
        RAISE EXCEPTION 'Invalid receipt input';
    END IF;

    v_number := NULLIF(
        btrim(p_receipt->>'receipt_number'), ''
    );

    v_type := p_receipt->>'receipt_type';
    v_items := p_receipt->'line_items';
    v_payments := p_receipt->'payments';

    IF v_number IS NULL
       OR length(v_number) > 256
       OR v_type IS NULL
       OR v_type NOT IN ('SALE', 'REFUND')
       OR jsonb_typeof(p_receipt->'receipt_date')
            IS DISTINCT FROM 'string'
       OR NULLIF(p_receipt->>'receipt_date', '') IS NULL
       OR jsonb_typeof(p_receipt->'total_money')
            IS DISTINCT FROM 'number'
       OR jsonb_typeof(v_items)
            IS DISTINCT FROM 'array'
       OR jsonb_typeof(v_payments)
            IS DISTINCT FROM 'array'
    THEN
        RAISE EXCEPTION 'Invalid receipt structure';
    END IF;

    -- Pilot safety limits. Larger receipts fail
    -- rather than being silently truncated.

    IF jsonb_array_length(v_items) > 500
       OR jsonb_array_length(v_payments) > 100
    THEN
        RAISE EXCEPTION 'Receipt exceeds import limits';
    END IF;

    -- 2. Check that the requested business exists.

    IF NOT EXISTS (
        SELECT 1
        FROM public.businesses AS b
        WHERE b.id = p_business_id
    ) THEN
        RAISE EXCEPTION 'Business not found';
    END IF;

    -- 3. Validate all child entries before writing.

    FOR v_item IN
        SELECT value
        FROM jsonb_array_elements(v_items)
    LOOP
        IF jsonb_typeof(v_item)
                IS DISTINCT FROM 'object'
           OR NULLIF(btrim(v_item->>'item_name'), '')
                IS NULL
           OR jsonb_typeof(v_item->'quantity')
                IS DISTINCT FROM 'number'
        THEN
            RAISE EXCEPTION 'Invalid receipt line item';
        END IF;

        -- Check optional monetary fields, if supplied.
        IF EXISTS (
            SELECT 1
            FROM (
                VALUES
                    ('price'),
                    ('total_money'),
                    ('total_discount'),
                    ('total_tax'),
                    ('cost')
            ) AS f(key)
            WHERE v_item ? f.key
              AND jsonb_typeof(v_item->f.key)
                    NOT IN ('number', 'null')
        ) THEN
            RAISE EXCEPTION 'Invalid line item amount';
        END IF;
    END LOOP;

    FOR v_payment IN
        SELECT value
        FROM jsonb_array_elements(v_payments)
    LOOP
        IF jsonb_typeof(v_payment)
                IS DISTINCT FROM 'object'
           OR jsonb_typeof(v_payment->'amount')
                IS DISTINCT FROM 'number'
        THEN
            RAISE EXCEPTION 'Invalid receipt payment';
        END IF;
    END LOOP;

    -- 4. Serialize concurrent imports of the
    -- same business and external receipt number.
    -- The lock is released at transaction end.

    PERFORM pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtextextended(
            p_business_id::text || ':loyverse:' || v_number,
            0
        )
    );

    -- 5. Upsert the parent receipt.
    -- The existing unique constraint prevents duplicates.

    INSERT INTO public.pos_sales (
        business_id,
        provider,
        external_receipt_number,
        receipt_type,
        receipt_date,
        source_created_at,
        source_updated_at,
        cancelled_at,
        store_id,
        pos_device_id,
        total_money,
        total_tax,
        total_discount,
        tip,
        surcharge,
        related_receipt_number,
        last_seen_at,
        updated_at
    )
    VALUES (
        p_business_id,
        'loyverse',
        v_number,
        v_type,
        (p_receipt->>'receipt_date')::timestamptz,
        NULLIF(p_receipt->>'source_created_at', '')
            ::timestamptz,
        NULLIF(p_receipt->>'source_updated_at', '')
            ::timestamptz,
        NULLIF(p_receipt->>'cancelled_at', '')
            ::timestamptz,
        p_receipt->>'store_id',
        p_receipt->>'pos_device_id',
        (p_receipt->>'total_money')::numeric,
        (p_receipt->>'total_tax')::numeric,
        (p_receipt->>'total_discount')::numeric,
        (p_receipt->>'tip')::numeric,
        (p_receipt->>'surcharge')::numeric,
        p_receipt->>'related_receipt_number',
        now(),
        now()
    )
    ON CONFLICT (
        business_id, provider, external_receipt_number
    )
    DO UPDATE SET
        receipt_type = EXCLUDED.receipt_type,
        receipt_date = EXCLUDED.receipt_date,
        source_created_at = EXCLUDED.source_created_at,
        source_updated_at = EXCLUDED.source_updated_at,
        cancelled_at = EXCLUDED.cancelled_at,
        store_id = EXCLUDED.store_id,
        pos_device_id = EXCLUDED.pos_device_id,
        total_money = EXCLUDED.total_money,
        total_tax = EXCLUDED.total_tax,
        total_discount = EXCLUDED.total_discount,
        tip = EXCLUDED.tip,
        surcharge = EXCLUDED.surcharge,
        related_receipt_number =
            EXCLUDED.related_receipt_number,
        last_seen_at = now(),
        updated_at = now()
    RETURNING id INTO v_sale_id;

    -- 6. Replace child records as one transaction.
    -- If any insert fails, PostgreSQL rolls back
    -- the entire function call.

    DELETE FROM public.pos_sale_items
    WHERE sale_id = v_sale_id
      AND business_id = p_business_id;

    DELETE FROM public.pos_sale_payments
    WHERE sale_id = v_sale_id
      AND business_id = p_business_id;

    -- 7. Insert all line items.

    v_index := 0;

    FOR v_item IN
        SELECT value
        FROM jsonb_array_elements(v_items)
    LOOP
        INSERT INTO public.pos_sale_items (
            business_id,
            sale_id,
            line_index,
            external_item_id,
            external_variant_id,
            item_name,
            sku,
            quantity,
            price,
            total_money,
            total_discount,
            total_tax,
            cost
        )
        VALUES (
            p_business_id,
            v_sale_id,
            v_index,
            v_item->>'external_item_id',
            v_item->>'external_variant_id',
            btrim(v_item->>'item_name'),
            v_item->>'sku',
            (v_item->>'quantity')::numeric,
            (v_item->>'price')::numeric,
            (v_item->>'total_money')::numeric,
            (v_item->>'total_discount')::numeric,
            (v_item->>'total_tax')::numeric,
            (v_item->>'cost')::numeric
        );

        v_index := v_index + 1;
    END LOOP;

    -- 8. Insert all payments.

    v_index := 0;

    FOR v_payment IN
        SELECT value
        FROM jsonb_array_elements(v_payments)
    LOOP
        INSERT INTO public.pos_sale_payments (
            business_id,
            sale_id,
            payment_index,
            payment_type_id,
            payment_type_name,
            amount
        )
        VALUES (
            p_business_id,
            v_sale_id,
            v_index,
            v_payment->>'payment_type_id',
            v_payment->>'payment_type_name',
            (v_payment->>'amount')::numeric
        );

        v_index := v_index + 1;
    END LOOP;

    RETURN v_sale_id;
END;
$$;

-- Remove default execution permissions.

REVOKE ALL ON FUNCTION
public.save_pos_receipt_atomic(UUID, JSONB)
FROM PUBLIC, anon, authenticated, service_role;

-- Only trusted backend code can save receipts.

GRANT EXECUTE ON FUNCTION
public.save_pos_receipt_atomic(UUID, JSONB)
TO service_role;

COMMIT;
