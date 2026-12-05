
-- BusinessPilot Migration 011
-- Loyverse products and product variants.
-- Read-only for business owners.
-- Synchronization writes restricted to backend.
-- No POS credentials stored here.

BEGIN;

-- 1. Products / Loyverse items

CREATE TABLE public.pos_products (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    business_id UUID NOT NULL
        REFERENCES public.businesses(id)
        ON DELETE CASCADE,

    provider TEXT NOT NULL DEFAULT 'loyverse'
        CHECK (provider = 'loyverse'),

    external_item_id TEXT NOT NULL
        CHECK (length(trim(external_item_id)) > 0),

    name TEXT NOT NULL
        CHECK (length(trim(name)) > 0),

    category_id TEXT,
    description TEXT,

    -- Preserve additional source fields for
    -- future parsing without schema changes.
    source_data JSONB NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(source_data) = 'object'),

    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,

    source_created_at TIMESTAMPTZ,
    source_updated_at TIMESTAMPTZ,

    last_seen_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT pos_products_business_external_unique
        UNIQUE (business_id, provider, external_item_id),

    CONSTRAINT pos_products_id_business_unique
        UNIQUE (id, business_id)
);

-- 2. Product variants / SKUs

CREATE TABLE public.pos_product_variants (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    business_id UUID NOT NULL
        REFERENCES public.businesses(id)
        ON DELETE CASCADE,

    product_id UUID NOT NULL,

    provider TEXT NOT NULL DEFAULT 'loyverse'
        CHECK (provider = 'loyverse'),

    external_variant_id TEXT NOT NULL
        CHECK (length(trim(external_variant_id)) > 0),

    sku TEXT,
    barcode TEXT,

    option1_value TEXT,
    option2_value TEXT,
    option3_value TEXT,

    -- Prices and costs are nullable because
    -- the API may not provide every value.
    default_price NUMERIC(18, 4)
        CHECK (default_price >= 0),

    cost NUMERIC(18, 4)
        CHECK (cost >= 0),

    source_data JSONB NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(source_data) = 'object'),

    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,

    last_seen_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    -- A variant must belong to a product
    -- from the same business.
    CONSTRAINT pos_variants_product_business_fk
        FOREIGN KEY (product_id, business_id)
        REFERENCES public.pos_products(id, business_id)
        ON DELETE CASCADE,

    CONSTRAINT pos_variants_business_external_unique
        UNIQUE (business_id, provider, external_variant_id)
);

-- 3. Indexes for tenant-scoped queries

CREATE INDEX pos_products_business_name_idx
    ON public.pos_products(business_id, name);

CREATE INDEX pos_products_business_updated_idx
    ON public.pos_products(
        business_id,
        source_updated_at DESC
    );

CREATE INDEX pos_variants_product_idx
    ON public.pos_product_variants(product_id);

CREATE INDEX pos_variants_business_sku_idx
    ON public.pos_product_variants(business_id, sku);

-- 4. Enable Row Level Security

ALTER TABLE public.pos_products
    ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.pos_product_variants
    ENABLE ROW LEVEL SECURITY;

-- 5. Owner-only read policies

CREATE POLICY "Owners can read their POS products"
ON public.pos_products
FOR SELECT
TO authenticated
USING (
    EXISTS (
        SELECT 1
        FROM public.businesses AS b
        WHERE b.id = pos_products.business_id
          AND b.owner_id = (SELECT auth.uid())
    )
);

CREATE POLICY "Owners can read their POS variants"
ON public.pos_product_variants
FOR SELECT
TO authenticated
USING (
    EXISTS (
        SELECT 1
        FROM public.businesses AS b
        WHERE b.id = pos_product_variants.business_id
          AND b.owner_id = (SELECT auth.uid())
    )
);

-- 6. Restrict table access

REVOKE ALL ON TABLE public.pos_products
    FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON TABLE public.pos_product_variants
    FROM PUBLIC, anon, authenticated, service_role;

-- Signed-in users may read their own data.
-- RLS further restricts accessible rows.

GRANT SELECT ON TABLE public.pos_products
    TO authenticated;

GRANT SELECT ON TABLE public.pos_product_variants
    TO authenticated;

-- Trusted synchronization backend only.
-- Service-role credentials must never
-- be included in Flutter.

GRANT SELECT, INSERT, UPDATE, DELETE
ON TABLE public.pos_products
TO service_role;

GRANT SELECT, INSERT, UPDATE, DELETE
ON TABLE public.pos_product_variants
TO service_role;

COMMIT;
