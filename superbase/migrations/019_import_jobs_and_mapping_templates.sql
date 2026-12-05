-- BusinessPilot Migration 019 — spreadsheet import metadata foundation.
-- Requires Migration 018 (public.business_data_sources).
-- Additive only; no changes to existing Loyverse tables, data or functions.
-- This step stores metadata only; no uploaded file bytes or source rows.
BEGIN;

-- Reusable, versioned column mapping for a spreadsheet source.
CREATE TABLE public.spreadsheet_mapping_templates (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL,
  source_id uuid NOT NULL,
  name text NOT NULL,
  dataset_type text NOT NULL CHECK (dataset_type IN (
    'sales_transactions', 'sales_summary', 'products', 'inventory_snapshot'
  )),
  -- Mapping of canonical field names to source column names.
  -- Actual mapping validation will occur in the upcoming server-side importer.
  column_mapping jsonb NOT NULL DEFAULT '{}'::jsonb,
  format_options jsonb NOT NULL DEFAULT '{}'::jsonb,
  version integer NOT NULL DEFAULT 1 CHECK (version > 0),
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT mapping_template_source_fk FOREIGN KEY (business_id, source_id)
    REFERENCES public.business_data_sources(business_id, id) ON DELETE CASCADE,
  CONSTRAINT mapping_template_name_valid CHECK (length(btrim(name)) BETWEEN 1 AND 120),
  CONSTRAINT mapping_template_column_mapping_object CHECK (jsonb_typeof(column_mapping) = 'object'),
  CONSTRAINT mapping_template_format_options_object CHECK (jsonb_typeof(format_options) = 'object'),
  CONSTRAINT mapping_template_tenant_id UNIQUE (business_id, id),
  CONSTRAINT mapping_template_name_unique UNIQUE (business_id, source_id, name)
);

CREATE INDEX spreadsheet_mapping_templates_source_idx
  ON public.spreadsheet_mapping_templates (business_id, source_id, is_active);

-- Durable, business-scoped import attempt. No original filenames, row contents,
-- customer data or storage URLs are recorded in this metadata table.
CREATE TABLE public.spreadsheet_import_jobs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL,
  source_id uuid NOT NULL,
  mapping_template_id uuid,
  dataset_type text NOT NULL CHECK (dataset_type IN (
    'sales_transactions', 'sales_summary', 'products', 'inventory_snapshot'
  )),
  status text NOT NULL DEFAULT 'created' CHECK (status IN (
    'created', 'validating', 'preview_ready', 'importing', 'completed', 'failed', 'cancelled'
  )),
  -- Idempotency token supplied/derived by a trusted backend; not a file name.
  import_key text NOT NULL,
  file_sha256 text CHECK (file_sha256 IS NULL OR file_sha256 ~ '^[0-9a-f]{64}$'),
  original_format text NOT NULL CHECK (original_format IN ('csv', 'xlsx')),
  total_rows integer NOT NULL DEFAULT 0 CHECK (total_rows >= 0),
  valid_rows integer NOT NULL DEFAULT 0 CHECK (valid_rows >= 0),
  imported_rows integer NOT NULL DEFAULT 0 CHECK (imported_rows >= 0),
  skipped_rows integer NOT NULL DEFAULT 0 CHECK (skipped_rows >= 0),
  rejected_rows integer NOT NULL DEFAULT 0 CHECK (rejected_rows >= 0),
  error_code text, -- Safe machine-readable code only; no raw file data
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  finished_at timestamptz,
  CONSTRAINT spreadsheet_import_jobs_source_fk FOREIGN KEY (business_id, source_id)
    REFERENCES public.business_data_sources(business_id, id) ON DELETE CASCADE,
  CONSTRAINT spreadsheet_import_jobs_template_fk FOREIGN KEY (business_id, mapping_template_id)
    REFERENCES public.spreadsheet_mapping_templates(business_id, id),
  CONSTRAINT spreadsheet_import_jobs_key_valid CHECK (
    length(import_key) BETWEEN 8 AND 160
    AND import_key ~ '^[a-zA-Z0-9:_-]+$'
  ),
  CONSTRAINT spreadsheet_import_jobs_counts_valid CHECK (
    valid_rows <= total_rows
    AND imported_rows + skipped_rows + rejected_rows <= total_rows
  ),
  CONSTRAINT spreadsheet_import_jobs_finished_valid CHECK (
    (status IN ('completed', 'failed', 'cancelled') AND finished_at IS NOT NULL)
    OR (status NOT IN ('completed', 'failed', 'cancelled') AND finished_at IS NULL)
  ),
  CONSTRAINT spreadsheet_import_jobs_business_id_unique UNIQUE (business_id, id),
  CONSTRAINT spreadsheet_import_jobs_idempotent UNIQUE (business_id, source_id, import_key)
);

CREATE INDEX spreadsheet_import_jobs_history_idx
  ON public.spreadsheet_import_jobs (business_id, created_at DESC);
CREATE INDEX spreadsheet_import_jobs_source_idx
  ON public.spreadsheet_import_jobs (business_id, source_id, status);

ALTER TABLE public.spreadsheet_mapping_templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.spreadsheet_import_jobs ENABLE ROW LEVEL SECURITY;

-- No client policies in this step: trusted backend only.
REVOKE ALL ON TABLE public.spreadsheet_mapping_templates,
  public.spreadsheet_import_jobs FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.spreadsheet_mapping_templates,
  public.spreadsheet_import_jobs TO service_role;

COMMENT ON TABLE public.spreadsheet_mapping_templates IS
  'Tenant-scoped reusable mapping metadata. Validate mapping semantics on server before use.';
COMMENT ON TABLE public.spreadsheet_import_jobs IS
  'Tenant-scoped spreadsheet import attempt metadata. No uploaded file contents.';

COMMIT;
