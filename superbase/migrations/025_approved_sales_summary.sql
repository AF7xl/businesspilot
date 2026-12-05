-- BusinessPilot Step 11E-Y / Migration 025
-- Backend-only, source-independent APPROVED transaction summary.
-- Does not reconcile, approve or alter transactions.
-- Does not include Loyverse pos_sales until canonical adapter/reconciliation exists.
BEGIN;

CREATE OR REPLACE FUNCTION public.get_approved_sales_summary(
    p_business_id uuid
)
RETURNS TABLE (
    currency text,
    sale_count bigint,
    refund_count bigint,
    gross_sales numeric,
    refund_amount numeric,
    net_sales numeric
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $fn$
    SELECT
        t.currency,
        COUNT(*) FILTER (WHERE t.transaction_type = 'SALE') AS sale_count,
        COUNT(*) FILTER (WHERE t.transaction_type = 'REFUND') AS refund_count,
        COALESCE(SUM(t.total_amount) FILTER (
            WHERE t.transaction_type = 'SALE'
        ), 0)::numeric AS gross_sales,
        COALESCE(SUM(t.total_amount) FILTER (
            WHERE t.transaction_type = 'REFUND'
        ), 0)::numeric AS refund_amount,
        (
            COALESCE(SUM(t.total_amount) FILTER (
                WHERE t.transaction_type = 'SALE'
            ), 0)
            -
            COALESCE(SUM(t.total_amount) FILTER (
                WHERE t.transaction_type = 'REFUND'
            ), 0)
        )::numeric AS net_sales
    FROM public.business_sales_transactions AS t
    WHERE t.business_id = p_business_id
      AND t.reporting_state = 'approved'
      AND t.is_cancelled = false
    GROUP BY t.currency
    ORDER BY t.currency;
$fn$;

-- PostgreSQL grants EXECUTE to PUBLIC on functions by default;
-- remove all client access. The function is intended for trusted
-- backend use, after a separate audited reconciliation/approval process.
REVOKE ALL ON FUNCTION public.get_approved_sales_summary(uuid)
    FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_approved_sales_summary(uuid)
    TO service_role;

COMMENT ON FUNCTION public.get_approved_sales_summary(uuid) IS
    'Trusted-backend only: sums approved, noncancelled canonical transactions per currency; refunds subtract. No cross-source reconciliation is performed here.';
COMMIT;
