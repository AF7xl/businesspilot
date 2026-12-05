-- BusinessPilot Migration 018: provider-independent, organization-scoped source registry.
-- Requires public.businesses(id uuid), which is already present in the project.
-- Additive only: does not update Loyverse connections, products, sales or sync state.
-- No secrets, uploaded files, or customer datasets are stored here.
BEGIN;

CREATE TABLE public.business_data_sources (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  -- An opaque, stable identifier within a business, assigned by a trusted backend.
  -- Example: 'loyverse:connection:<uuid>' or 'spreadsheet:dataset:<uuid>'.
  -- NEVER use access tokens, filenames with customer data, or credentials as keys.
  source_key text NOT NULL,
  source_kind text NOT NULL CHECK (
    source_kind IN ('pos_api', 'spreadsheet', 'erp_api', 'accounting_api', 'other_api')
  ),
  provider text, -- e.g. 'loyverse'; NULL for an independent spreadsheet dataset
  display_name text NOT NULL,
  status text NOT NULL DEFAULT 'active'
    CHECK (status IN ('active', 'paused', 'archived')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT business_data_sources_key_format CHECK (
    length(source_key) BETWEEN 3 AND 160
    AND source_key ~ '^[a-z0-9][a-z0-9:_-]*$'
  ),
  CONSTRAINT business_data_sources_provider_format CHECK (
    provider IS NULL OR
    (length(provider) BETWEEN 2 AND 64 AND provider ~ '^[a-z0-9][a-z0-9_-]*$')
  ),
  CONSTRAINT business_data_sources_display_name_format CHECK (
    length(btrim(display_name)) BETWEEN 1 AND 120
  ),
  CONSTRAINT business_data_sources_unique_key UNIQUE (business_id, source_key),
  -- Supports future tenant-safe composite foreign keys.
  CONSTRAINT business_data_sources_unique_business_id UNIQUE (business_id, id)
);

CREATE INDEX business_data_sources_by_business_idx
  ON public.business_data_sources (business_id, status, created_at DESC);

ALTER TABLE public.business_data_sources ENABLE ROW LEVEL SECURITY;
-- No authenticated/anon policies: only backend service_role currently manages sources.
REVOKE ALL ON TABLE public.business_data_sources
  FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.business_data_sources
  TO service_role;

COMMENT ON TABLE public.business_data_sources IS
  'Tenant-scoped metadata registry for API and spreadsheet input sources; no secrets or raw files.';
COMMENT ON COLUMN public.business_data_sources.source_key IS
  'Stable, opaque idempotency key within a business; not a credential or filename.';

COMMIT;
