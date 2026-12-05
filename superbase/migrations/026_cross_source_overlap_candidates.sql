-- BusinessPilot Step 11E-Z / Migration 026
-- Read-only cross-source canonical transaction overlap candidates.
-- This is NOT an approval, exclusion, merge, or automatic deduplication tool.
-- Exact-ID evidence is stronger, but IDs may be reused across providers.
-- Same date+amount+currency+type is a WEAK match requiring manual review.
BEGIN;

CREATE OR REPLACE FUNCTION public.find_cross_source_sales_overlap_candidates(
  p_business_id uuid,
  p_limit integer DEFAULT 100
)
RETURNS TABLE (
  left_transaction_id uuid,
  right_transaction_id uuid,
  left_source_id uuid,
  right_source_id uuid,
  left_external_transaction_id text,
  right_external_transaction_id text,
  transaction_date date,
  transaction_type text,
  currency text,
  total_amount numeric,
  match_reason text,
  left_reporting_state text,
  right_reporting_state text
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $fn$
  SELECT
    a.id,
    b.id,
    a.source_id,
    b.source_id,
    a.external_transaction_id,
    b.external_transaction_id,
    a.transaction_date,
    a.transaction_type,
    a.currency,
    a.total_amount,
    CASE
      WHEN a.external_transaction_id = b.external_transaction_id
        THEN 'same_external_id_and_financial_fields'
      ELSE 'same_date_type_currency_amount_review_required'
    END AS match_reason,
    a.reporting_state,
    b.reporting_state
  FROM public.business_sales_transactions AS a
  JOIN public.business_sales_transactions AS b
    ON b.business_id = a.business_id
   AND b.source_id <> a.source_id
   AND b.id > a.id
   AND b.transaction_date = a.transaction_date
   AND b.transaction_type = a.transaction_type
   AND b.currency = a.currency
   AND b.total_amount = a.total_amount
  WHERE a.business_id = p_business_id
    AND a.is_cancelled = false
    AND b.is_cancelled = false
  ORDER BY
    CASE WHEN a.external_transaction_id = b.external_transaction_id THEN 0 ELSE 1 END,
    a.transaction_date DESC,
    a.id,
    b.id
  LIMIT LEAST(GREATEST(COALESCE(p_limit, 100), 1), 500);
$fn$;

-- Default PUBLIC execute must be revoked: only the trusted backend may inspect
-- cross-source candidate associations. The function does not bypass RLS.
REVOKE ALL ON FUNCTION public.find_cross_source_sales_overlap_candidates(uuid, integer)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.find_cross_source_sales_overlap_candidates(uuid, integer)
  TO service_role;

COMMENT ON FUNCTION public.find_cross_source_sales_overlap_candidates(uuid, integer) IS
  'Trusted-backend read-only candidate detector for cross-source transaction overlaps; same date/type/currency/amount, with exact external ID noted when present. No auto decisions or changes. Does not inspect Loyverse pos_sales until an adapter populates canonical rows.';

COMMIT;
