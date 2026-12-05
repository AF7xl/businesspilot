
-- BusinessPilot Migration 012
-- Secure Loyverse sales database
-- Step 11A
--
-- Creates:
--   1. pos_sales
--   2. pos_sale_items
--   3. pos_sale_payments
--
-- No existing data or functions are modified.

BEGIN;

-- =============================================
-- 1. SALES / RECEIPTS
-- =============================================

CREATE TABLE public.pos_sales (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    business_id UUID NOT NULL
        REFERENCES public.businesses(id)
        ON DELETE CASCADE,

    provider TEXT NOT NULL DEFAULT 'loyverse'
        CHECK (provider = 'loyverse'),

    external_receipt_number TEXT NOT NULL
        CHECK (length(trim(external_receipt_number)) > 0),

    receipt_type TEXT NOT NULL
        CHECK (receipt_type IN ('SALE', 'REFUND')),

    receipt_date TIMESTAMPTZ NOT NULL,

    source_created_at TIMESTAMPTZ,
    source_updated_at TIMESTAMPTZ,
    cancelled_at TIMESTAMPTZ,

    store_id TEXT,
    pos_device_id TEXT,

    -- Amounts are stored exactly as supplied
    -- by the provider after validation.
    -- Refund sign is applied during analytics.

    total_money NUMERIC(18, 4) NOT NULL
        CHECK (total_money >= 0),

    total_tax NUMERIC(18, 4),
    total_discount NUMERIC(18, 4),
    tip NUMERIC(18, 4),
    surcharge NUMERIC(18, 4),

    -- A refund may refer to another receipt.
    -- The provider's reference is optional.
    related_receipt_number TEXT,

    last_seen_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    -- Prevent duplicate imports.
    CONSTRAINT pos_sales_external_unique
        UNIQUE (
            business_id,
            provider,
            external_receipt_number
        ),

    -- Used for tenant-safe child relationships.
    CONSTRAINT pos_sales_id_business_unique
        UNIQUE (id, business_id)
);

-- =============================================
-- 2. RECEIPT LINE ITEMS
-- =============================================

CREATE TABLE public.pos_sale_items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    business_id UUID NOT NULL
        REFERENCES public.businesses(id)
        ON DELETE CASCADE,

    sale_id UUID NOT NULL,

    -- Zero-based source array position.
    -- Makes repeated sync deterministic.
    line_index INTEGER NOT NULL
        CHECK (line_index >= 0),

    external_item_id TEXT,
    external_variant_id TEXT,

    item_name TEXT NOT NULL
        CHECK (length(trim(item_name)) > 0),

    sku TEXT,

    quantity NUMERIC(18, 4) NOT NULL,

    price NUMERIC(18, 4),
    total_money NUMERIC(18, 4),
    total_discount NUMERIC(18, 4),
    total_tax NUMERIC(18, 4),
    cost NUMERIC(18, 4),

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    -- A line item must belong to a receipt
    -- from the same business.
    CONSTRAINT pos_sale_items_sale_fk
        FOREIGN KEY (sale_id, business_id)
        REFERENCES public.pos_sales(id, business_id)
        ON DELETE CASCADE,

    CONSTRAINT pos_sale_items_unique_line
        UNIQUE (sale_id, line_index)
);

-- =============================================
-- 3. RECEIPT PAYMENTS
-- =============================================

CREATE TABLE public.pos_sale_payments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    business_id UUID NOT NULL
        REFERENCES public.businesses(id)
        ON DELETE CASCADE,

    sale_id UUID NOT NULL,

    -- Zero-based position in receipt payments.
    payment_index INTEGER NOT NULL
        CHECK (payment_index >= 0),

    payment_type_id TEXT,
    payment_type_name TEXT,

    amount NUMERIC(18, 4) NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT pos_sale_payments_sale_fk
        FOREIGN KEY (sale_id, business_id)
        REFERENCES public.pos_sales(id, business_id)
        ON DELETE CASCADE,

    CONSTRAINT pos_sale_payments_unique_line
        UNIQUE (sale_id, payment_index)
);

-- =============================================
-- 4. INDEXES
-- =============================================

CREATE INDEX pos_sales_business_date_idx
    ON public.pos_sales (
        business_id,
        receipt_date DESC
    );

CREATE INDEX pos_sales_business_type_date_idx
    ON public.pos_sales (
        business_id,
        receipt_type,
        receipt_date DESC
    );

CREATE INDEX pos_sales_business_updated_idx
    ON public.pos_sales (
        business_id,
        source_updated_at DESC
    );

CREATE INDEX pos_sale_items_sale_idx
    ON public.pos_sale_items(sale_id);

CREATE INDEX pos_sale_items_product_idx
    ON public.pos_sale_items(
        business_id,
        external_variant_id
    );

CREATE INDEX pos_sale_payments_sale_idx
    ON public.pos_sale_payments(sale_id);

-- =============================================
-- 5. ENABLE RLS
-- =============================================

ALTER TABLE public.pos_sales
    ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.pos_sale_items
    ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.pos_sale_payments
    ENABLE ROW LEVEL SECURITY;

-- =============================================
-- 6. BUSINESS OWNER READ POLICIES
-- =============================================

CREATE POLICY "Owners read own sales"
ON public.pos_sales
FOR SELECT
TO authenticated
USING (
    EXISTS (
        SELECT 1
        FROM public.businesses AS b
        WHERE b.id = pos_sales.business_id
          AND b.owner_id = (SELECT auth.uid())
    )
);

CREATE POLICY "Owners read own sale items"
ON public.pos_sale_items
FOR SELECT
TO authenticated
USING (
    EXISTS (
        SELECT 1
        FROM public.businesses AS b
        WHERE b.id = pos_sale_items.business_id
          AND b.owner_id = (SELECT auth.uid())
    )
);

CREATE POLICY "Owners read own payments"
ON public.pos_sale_payments
FOR SELECT
TO authenticated
USING (
    EXISTS (
        SELECT 1
        FROM public.businesses AS b
        WHERE b.id = pos_sale_payments.business_id
          AND b.owner_id = (SELECT auth.uid())
    )
);

-- =============================================
-- 7. TABLE PERMISSIONS
-- =============================================

REVOKE ALL ON TABLE
    public.pos_sales,
    public.pos_sale_items,
    public.pos_sale_payments
FROM PUBLIC, anon, authenticated, service_role;

-- Signed-in owners have read-only access.
-- RLS limits which business rows they can see.

GRANT SELECT ON TABLE
    public.pos_sales,
    public.pos_sale_items,
    public.pos_sale_payments
TO authenticated;

-- Backend handles all synchronization writes.

GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE
    public.pos_sales,
    public.pos_sale_items,
    public.pos_sale_payments
TO service_role;

COMMIT;
