
-- BusinessPilot Step 043G-1
-- Secure read-only transaction comparison API
-- STAGING ONLY
-- No financial records are modified

BEGIN;

CREATE OR REPLACE FUNCTION
public.get_business_transaction_comparison(
    p_business_id uuid,
    p_first_transaction_id uuid,
    p_second_transaction_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_first jsonb;
    v_second jsonb;
BEGIN
    IF p_business_id IS NULL
       OR p_first_transaction_id IS NULL
       OR p_second_transaction_id IS NULL
       OR p_first_transaction_id =
          p_second_transaction_id
    THEN
        RAISE EXCEPTION 'Invalid comparison request';
    END IF;

    IF auth.uid() IS NULL
       OR NOT EXISTS (
           SELECT 1
           FROM public.businesses b
           WHERE b.id = p_business_id
             AND b.owner_id = auth.uid()
       )
    THEN
        RAISE EXCEPTION 'Business access denied'
            USING ERRCODE = '42501';
    END IF;

    SELECT jsonb_build_object(
        'id', t.id,
        'source_id', t.source_id,
        'source_kind', s.source_kind,
        'transaction_id', t.external_transaction_id,
        'date', t.transaction_date,
        'currency', t.currency,
        'amount', t.total_amount,
        'type', t.transaction_type,
        'status', t.reporting_state,
        'cancelled', t.is_cancelled,
        'store', t.store_name,
        'payment_method', t.payment_method
    )
    INTO v_first
    FROM public.business_sales_transactions t
    JOIN public.business_data_sources s
      ON s.id = t.source_id
     AND s.business_id = t.business_id
    WHERE t.business_id = p_business_id
      AND t.id = p_first_transaction_id;

    SELECT jsonb_build_object(
        'id', t.id,
        'source_id', t.source_id,
        'source_kind', s.source_kind,
        'transaction_id', t.external_transaction_id,
        'date', t.transaction_date,
        'currency', t.currency,
        'amount', t.total_amount,
        'type', t.transaction_type,
        'status', t.reporting_state,
        'cancelled', t.is_cancelled,
        'store', t.store_name,
        'payment_method', t.payment_method
    )
    INTO v_second
    FROM public.business_sales_transactions t
    JOIN public.business_data_sources s
      ON s.id = t.source_id
     AND s.business_id = t.business_id
    WHERE t.business_id = p_business_id
      AND t.id = p_second_transaction_id;

    IF v_first IS NULL OR v_second IS NULL THEN
        RAISE EXCEPTION 'Transactions not found';
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'first_transaction', v_first,
        'second_transaction', v_second,
        'different_sources',
          v_first->>'source_id' <>
          v_second->>'source_id',
        'same_amount',
          (v_first->>'amount')::numeric =
          (v_second->>'amount')::numeric,
        'same_date',
          v_first->>'date' =
          v_second->>'date',
        'same_currency',
          v_first->>'currency' =
          v_second->>'currency',
        'same_type',
          v_first->>'type' =
          v_second->>'type',
        'database_writes', 0
    );
END;
$function$;

REVOKE ALL ON FUNCTION
public.get_business_transaction_comparison(uuid,uuid,uuid)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
public.get_business_transaction_comparison(uuid,uuid,uuid)
TO authenticated;

COMMIT;
