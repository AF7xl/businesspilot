-- BusinessPilot Step 11E-O / Migration 021
-- Atomic, source-scoped persistence primitive for normalized spreadsheet sales.
-- DOES NOT expose any client RPC; only service_role may invoke.
-- DOES NOT import anything until called by a future authorized backend.
-- All rows in a call succeed together or roll back together.
-- Pilot cap: 100 normalized transactions per call; not a product-wide limit.
BEGIN;

CREATE OR REPLACE FUNCTION public.save_spreadsheet_sales_atomic(
    p_business_id uuid,
    p_source_id uuid,
    p_import_job_id uuid,
    p_rows jsonb
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    v_row jsonb;
    v_id text;
    v_type text;
    v_date date;
    v_currency text;
    v_total numeric(18,4);
    v_tax numeric(18,4);
    v_discount numeric(18,4);
    v_store text;
    v_payment text;
    v_refund text;
    v_cancelled boolean;
    v_updated timestamptz;
    v_count integer;
    v_seen text[] := ARRAY[]::text[];
    v_inserted integer := 0;
    v_updated_count integer := 0;
    v_unchanged integer := 0;
    v_existing public.business_sales_transactions%ROWTYPE;
BEGIN
    -- Defense in depth: no authenticated/anon invocation even if grants drift.
    IF current_user <> 'service_role' THEN
        RAISE EXCEPTION 'backend_only' USING ERRCODE = '42501';
    END IF;

    IF p_business_id IS NULL OR p_source_id IS NULL OR p_import_job_id IS NULL
       OR p_rows IS NULL OR jsonb_typeof(p_rows) <> 'array' THEN
        RAISE EXCEPTION 'invalid_import_request' USING ERRCODE = '22023';
    END IF;

    v_count := jsonb_array_length(p_rows);
    IF v_count < 1 OR v_count > 100 THEN
        RAISE EXCEPTION 'invalid_batch_size' USING ERRCODE = '22023';
    END IF;

    -- Lock the job so another caller cannot commit a competing batch for it.
    PERFORM 1
    FROM public.spreadsheet_import_jobs AS j
    JOIN public.business_data_sources AS s
      ON s.id = j.source_id AND s.business_id = j.business_id
    WHERE j.id = p_import_job_id
      AND j.business_id = p_business_id
      AND j.source_id = p_source_id
      AND j.dataset_type = 'sales_transactions'
      AND j.status = 'importing'
      AND s.source_kind = 'spreadsheet'
      AND s.status = 'active'
    FOR UPDATE OF j;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'invalid_import_job_or_source' USING ERRCODE = '22023';
    END IF;

    -- Every field is normalized upstream; revalidate critical values here.
    -- No client-provided reporting_state is ever accepted.
    FOR v_row IN SELECT value FROM jsonb_array_elements(p_rows) LOOP
        IF jsonb_typeof(v_row) <> 'object' THEN
            RAISE EXCEPTION 'row_not_object' USING ERRCODE = '22023';
        END IF;
        v_id := v_row->>'external_transaction_id';
        v_type := v_row->>'transaction_type';
        v_currency := v_row->>'currency';

        IF v_id IS NULL OR length(btrim(v_id)) NOT BETWEEN 1 AND 120
          OR v_id <> btrim(v_id)
          OR v_type NOT IN ('SALE','REFUND')
          OR v_currency IS NULL OR v_currency !~ '^[A-Z]{3}$' THEN
            RAISE EXCEPTION 'invalid_identity_or_type' USING ERRCODE = '22023';
        END IF;
        IF v_id = ANY(v_seen) THEN
            RAISE EXCEPTION 'duplicate_id_within_batch' USING ERRCODE = '22023';
        END IF;
        v_seen := array_append(v_seen, v_id);

        IF (v_row->>'transaction_date') IS NULL
            OR (v_row->>'transaction_date') !~ '^\d{4}-\d{2}-\d{2}$'
            OR (v_row->>'total_amount') IS NULL
            OR jsonb_typeof(v_row->'total_amount') <> 'number' THEN
            RAISE EXCEPTION 'invalid_date_or_amount' USING ERRCODE = '22023';
        END IF;

        BEGIN
            v_date := (v_row->>'transaction_date')::date;
            v_total := (v_row->>'total_amount')::numeric(18,4);
            v_tax := CASE WHEN v_row->'tax_amount' IS NULL OR v_row->'tax_amount' = 'null'::jsonb
                       THEN NULL ELSE (v_row->>'tax_amount')::numeric(18,4) END;
            v_discount := CASE WHEN v_row->'discount_amount' IS NULL OR v_row->'discount_amount' = 'null'::jsonb
                       THEN NULL ELSE (v_row->>'discount_amount')::numeric(18,4) END;
            v_cancelled := coalesce((v_row->>'is_cancelled')::boolean, false);
            v_updated := CASE WHEN v_row->>'source_updated_at' IS NULL
                          THEN NULL ELSE (v_row->>'source_updated_at')::timestamptz END;
        EXCEPTION WHEN invalid_text_representation OR datetime_field_overflow OR numeric_value_out_of_range THEN
            RAISE EXCEPTION 'invalid_normalized_field' USING ERRCODE = '22023';
        END;

        IF v_total < 0 OR (v_tax IS NOT NULL AND v_tax < 0)
           OR (v_discount IS NOT NULL AND v_discount < 0)
           OR (v_row ? 'is_cancelled' AND jsonb_typeof(v_row->'is_cancelled') NOT IN ('boolean','null'))
           OR (v_row ? 'tax_amount' AND jsonb_typeof(v_row->'tax_amount') NOT IN ('number','null'))
           OR (v_row ? 'discount_amount' AND jsonb_typeof(v_row->'discount_amount') NOT IN ('number','null')) THEN
            RAISE EXCEPTION 'invalid_amount_or_flag' USING ERRCODE = '22023';
        END IF;

        v_store := v_row->>'store_name';
        v_payment := v_row->>'payment_method';
        v_refund := v_row->>'refund_of_external_transaction_id';
        IF v_refund IS NOT NULL AND v_type <> 'REFUND' THEN
            RAISE EXCEPTION 'invalid_refund_relation' USING ERRCODE = '22023';
        END IF;

        -- Serialize upserts on each receipt using the unique constraint.
        -- An unchanged reimport preserves approved state, but a changed
        -- transaction goes back to pending_review for reconciliation.
        SELECT * INTO v_existing
        FROM public.business_sales_transactions AS t
        WHERE t.business_id = p_business_id
          AND t.source_id = p_source_id
          AND t.external_transaction_id = v_id
        FOR UPDATE;

        IF NOT FOUND THEN
            INSERT INTO public.business_sales_transactions (
              business_id, source_id, import_job_id, external_transaction_id,
              transaction_date, transaction_type, currency, total_amount,
              tax_amount, discount_amount, store_name, payment_method,
              refund_of_external_transaction_id, is_cancelled, source_updated_at,
              reporting_state
            ) VALUES (
              p_business_id, p_source_id, p_import_job_id, v_id,
              v_date, v_type, v_currency, v_total, v_tax, v_discount,
              v_store, v_payment, v_refund, v_cancelled, v_updated,
              'pending_review'
            );
            v_inserted := v_inserted + 1;
        ELSIF v_existing.transaction_date IS NOT DISTINCT FROM v_date
          AND v_existing.transaction_type IS NOT DISTINCT FROM v_type
          AND v_existing.currency IS NOT DISTINCT FROM v_currency
          AND v_existing.total_amount IS NOT DISTINCT FROM v_total
          AND v_existing.tax_amount IS NOT DISTINCT FROM v_tax
          AND v_existing.discount_amount IS NOT DISTINCT FROM v_discount
          AND v_existing.store_name IS NOT DISTINCT FROM v_store
          AND v_existing.payment_method IS NOT DISTINCT FROM v_payment
          AND v_existing.refund_of_external_transaction_id IS NOT DISTINCT FROM v_refund
          AND v_existing.is_cancelled IS NOT DISTINCT FROM v_cancelled
          AND v_existing.source_updated_at IS NOT DISTINCT FROM v_updated THEN
            -- Same logical row; do not rewrite original import metadata.
            v_unchanged := v_unchanged + 1;
        ELSE
            UPDATE public.business_sales_transactions SET
              import_job_id = p_import_job_id,
              transaction_date = v_date,
              transaction_type = v_type,
              currency = v_currency,
              total_amount = v_total,
              tax_amount = v_tax,
              discount_amount = v_discount,
              store_name = v_store,
              payment_method = v_payment,
              refund_of_external_transaction_id = v_refund,
              is_cancelled = v_cancelled,
              source_updated_at = v_updated,
              reporting_state = 'pending_review',
              updated_at = now()
            WHERE business_id = p_business_id
              AND source_id = p_source_id
              AND external_transaction_id = v_id;
            v_updated_count := v_updated_count + 1;
        END IF;
    END LOOP;

    RETURN jsonb_build_object(
        'processed', v_count,
        'inserted', v_inserted,
        'updated', v_updated_count,
        'unchanged', v_unchanged,
        'reporting_state', 'pending_review_or_preserved'
    );
END;
$$;

REVOKE ALL ON FUNCTION public.save_spreadsheet_sales_atomic(uuid,uuid,uuid,jsonb)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.save_spreadsheet_sales_atomic(uuid,uuid,uuid,jsonb)
  TO service_role;

COMMENT ON FUNCTION public.save_spreadsheet_sales_atomic(uuid,uuid,uuid,jsonb) IS
  'Backend-only atomic upsert of up to 100 validated spreadsheet transactions; '
  'requires an active spreadsheet source and importing job; data held for reconciliation.';

COMMIT;
