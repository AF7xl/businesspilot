-- BusinessPilot Step 11E-N / Migration 020
-- Additive, provider-neutral transaction store for future CSV/XLSX and POS adapters.
-- Requires 018_business_data_sources and 019_import_jobs_and_mapping_templates.
-- Does not read or write existing Loyverse receipts, product data, or checkpoints.
BEGIN;

-- An import job must belong to the SAME business and SAME data source as its rows.
-- Existing (business_id, id) uniqueness alone is insufficient for that guarantee.
ALTER TABLE public.spreadsheet_import_jobs
  ADD CONSTRAINT spreadsheet_import_jobs_source_job_unique
  UNIQUE (business_id, source_id, id);

CREATE TABLE public.business_sales_transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL,
  source_id uuid NOT NULL,
  -- Stable, source-native receipt/transaction ID. Not a CSV row number.
  external_transaction_id text NOT NULL,
  transaction_date date NOT NULL,
  transaction_type text NOT NULL CHECK (transaction_type IN ('SALE', 'REFUND')),
  -- Keep refunds positive. Future reporting uses transaction_type to determine sign.
  currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
  total_amount numeric(18,4) NOT NULL CHECK (total_amount >= 0),
  tax_amount numeric(18,4) CHECK (tax_amount IS NULL OR tax_amount >= 0),
  discount_amount numeric(18,4) CHECK (discount_amount IS NULL OR discount_amount >= 0),
  store_name text,
  payment_method text,
  refund_of_external_transaction_id text,
  is_cancelled boolean NOT NULL DEFAULT false,
  source_updated_at timestamptz,
  import_job_id uuid,
  -- Prevent premature reporting of overlapping POS + spreadsheet datasets.
  -- Reporting will use approved records ONLY, after source reconciliation.
  reporting_state text NOT NULL DEFAULT 'pending_review'
    CHECK (reporting_state IN ('pending_review', 'approved', 'excluded')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),

  CONSTRAINT business_sales_transactions_external_id_valid CHECK (
    length(btrim(external_transaction_id)) BETWEEN 1 AND 120
  ),
  CONSTRAINT business_sales_transactions_store_valid CHECK (
    store_name IS NULL OR length(btrim(store_name)) BETWEEN 1 AND 120
  ),
  CONSTRAINT business_sales_transactions_payment_valid CHECK (
    payment_method IS NULL OR length(btrim(payment_method)) BETWEEN 1 AND 80
  ),
  CONSTRAINT business_sales_transactions_refund_ref_valid CHECK (
    refund_of_external_transaction_id IS NULL OR
    length(btrim(refund_of_external_transaction_id)) BETWEEN 1 AND 120
  ),
  CONSTRAINT business_sales_transactions_refund_relation_valid CHECK (
    refund_of_external_transaction_id IS NULL OR transaction_type = 'REFUND'
  ),
  -- Enforce organization/source membership, not just matching UUIDs.
  CONSTRAINT business_sales_transactions_source_fk
    FOREIGN KEY (business_id, source_id)
    REFERENCES public.business_data_sources (business_id, id),
  CONSTRAINT business_sales_transactions_job_fk
    FOREIGN KEY (business_id, source_id, import_job_id)
    REFERENCES public.spreadsheet_import_jobs (business_id, source_id, id),
  -- Reimports from the same source update the existing transaction;
  -- identical transaction numbers from different sources remain distinct.
  CONSTRAINT business_sales_transactions_idempotent
    UNIQUE (business_id, source_id, external_transaction_id),
  CONSTRAINT business_sales_transactions_tenant_id
    UNIQUE (business_id, id)
);

CREATE INDEX business_sales_transactions_business_date_idx
  ON public.business_sales_transactions (business_id, transaction_date DESC);
CREATE INDEX business_sales_transactions_source_date_idx
  ON public.business_sales_transactions (business_id, source_id, transaction_date DESC);
CREATE INDEX business_sales_transactions_job_idx
  ON public.business_sales_transactions (business_id, import_job_id)
  WHERE import_job_id IS NOT NULL;
CREATE INDEX business_sales_transactions_reporting_idx
  ON public.business_sales_transactions (business_id, transaction_date DESC)
  WHERE reporting_state = 'approved' AND is_cancelled = false;

ALTER TABLE public.business_sales_transactions ENABLE ROW LEVEL SECURITY;
-- No direct app policies yet: imports must be authorized by a trusted backend.
REVOKE ALL ON TABLE public.business_sales_transactions
  FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.business_sales_transactions
  TO service_role;

COMMENT ON TABLE public.business_sales_transactions IS
  'Source-aware canonical transaction-grain records. Pending review by default; not yet used in reports.';
COMMENT ON COLUMN public.business_sales_transactions.reporting_state IS
  'pending_review by default to avoid double counting overlapping POS and spreadsheet sources.';
COMMENT ON COLUMN public.business_sales_transactions.total_amount IS
  'Nonnegative source-currency amount. Refunds are identified by transaction_type, not negative totals.';
COMMIT;
