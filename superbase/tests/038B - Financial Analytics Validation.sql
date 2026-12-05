
-- BusinessPilot Step 038B
-- Financial Analytics Engine: Initial Validation
-- READ ONLY: No database changes
--
-- Business and currency are grouped separately.
-- Only approved, non-cancelled transactions
-- contribute to financial totals.
--
-- No profit or VAT liability is inferred.

WITH financial_summary AS (
    SELECT
        business_id,
        currency,

        COUNT(*) AS total_transactions,

        COUNT(*) FILTER (
            WHERE reporting_state = 'pending_review'
        ) AS pending_review_count,

        COUNT(*) FILTER (
            WHERE reporting_state = 'excluded'
        ) AS excluded_count,

        COUNT(*) FILTER (
            WHERE is_cancelled = true
        ) AS cancelled_count,

        COUNT(*) FILTER (
            WHERE reporting_state = 'approved'
              AND is_cancelled = false
              AND transaction_type = 'SALE'
        ) AS approved_sale_count,

        COUNT(*) FILTER (
            WHERE reporting_state = 'approved'
              AND is_cancelled = false
              AND transaction_type = 'REFUND'
        ) AS approved_refund_count,

        COALESCE(
            SUM(total_amount) FILTER (
                WHERE reporting_state = 'approved'
                  AND is_cancelled = false
                  AND transaction_type = 'SALE'
            ), 0
        ) AS gross_sales,

        COALESCE(
            SUM(total_amount) FILTER (
                WHERE reporting_state = 'approved'
                  AND is_cancelled = false
                  AND transaction_type = 'REFUND'
            ), 0
        ) AS refunds

    FROM public.business_sales_transactions

    GROUP BY business_id, currency
)

SELECT
    business_id,
    currency,
    total_transactions,
    pending_review_count,
    excluded_count,
    cancelled_count,
    approved_sale_count,
    approved_refund_count,

    gross_sales,
    refunds,

    gross_sales - refunds AS net_sales,

    ROUND(
        gross_sales /
        NULLIF(approved_sale_count, 0),
        2
    ) AS average_sale_value,

    CASE
        WHEN pending_review_count > 0
            THEN 'INCOMPLETE_REVIEW'

        WHEN approved_sale_count = 0
             AND approved_refund_count = 0
            THEN 'NO_APPROVED_ACTIVITY'

        ELSE 'REVIEW_COMPLETE'
    END AS reporting_status

FROM financial_summary

ORDER BY business_id, currency;
