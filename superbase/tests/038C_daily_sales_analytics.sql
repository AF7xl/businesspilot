
-- BusinessPilot Step 038C
-- Daily Sales Analytics Validation
-- READ ONLY
--
-- Separate businesses, dates and currencies.
-- Only approved, non-cancelled transactions
-- contribute to financial totals.

WITH daily_summary AS (
    SELECT
        business_id,
        transaction_date,
        currency,

        COUNT(*) AS total_transactions,

        COUNT(*) FILTER (
            WHERE reporting_state = 'pending_review'
        ) AS pending_review_count,

        COUNT(*) FILTER (
            WHERE reporting_state = 'approved'
              AND is_cancelled = false
              AND transaction_type = 'SALE'
        ) AS approved_sales_count,

        COUNT(*) FILTER (
            WHERE reporting_state = 'approved'
              AND is_cancelled = false
              AND transaction_type = 'REFUND'
        ) AS approved_refunds_count,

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
        ) AS refund_amount

    FROM public.business_sales_transactions

    GROUP BY
        business_id,
        transaction_date,
        currency
)

SELECT
    business_id,
    transaction_date,
    currency,
    total_transactions,
    pending_review_count,
    approved_sales_count,
    approved_refunds_count,
    gross_sales,
    refund_amount,
    gross_sales - refund_amount AS net_sales,

    CASE
        WHEN pending_review_count > 0
            THEN 'INCOMPLETE_REVIEW'
        ELSE 'NO_PENDING_REVIEW'
    END AS reporting_status

FROM daily_summary

ORDER BY
    business_id,
    transaction_date,
    currency;
