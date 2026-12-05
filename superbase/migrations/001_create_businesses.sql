
-- BusinessPilot: Initial business profiles table

CREATE TABLE public.businesses (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    owner_id UUID NOT NULL
        DEFAULT auth.uid()
        REFERENCES auth.users(id),

    name TEXT NOT NULL
        CHECK (char_length(trim(name)) BETWEEN 2 AND 120),

    industry TEXT NOT NULL
        DEFAULT 'other',

    currency TEXT NOT NULL
        DEFAULT 'USD'
        CHECK (currency ~ '^[A-Z]{3}$'),

    country_code TEXT
        CHECK (
            country_code IS NULL
            OR country_code ~ '^[A-Z]{2}$'
        ),

    timezone TEXT NOT NULL DEFAULT 'UTC',

    created_at TIMESTAMPTZ NOT NULL
        DEFAULT now(),

    updated_at TIMESTAMPTZ NOT NULL
        DEFAULT now()
);

-- Enable business-level row security

ALTER TABLE public.businesses
ENABLE ROW LEVEL SECURITY;

-- Only authenticated users have table access

REVOKE ALL ON public.businesses FROM anon;
GRANT SELECT, INSERT, UPDATE
ON public.businesses TO authenticated;

-- Owners can read their own businesses

CREATE POLICY "Owners can view own businesses"
ON public.businesses
FOR SELECT
TO authenticated
USING (
    owner_id = (SELECT auth.uid())
);

-- Owners can create businesses only for themselves

CREATE POLICY "Owners can create own businesses"
ON public.businesses
FOR INSERT
TO authenticated
WITH CHECK (
    owner_id = (SELECT auth.uid())
);

-- Owners can edit only their own businesses

CREATE POLICY "Owners can update own businesses"
ON public.businesses
FOR UPDATE
TO authenticated
USING (
    owner_id = (SELECT auth.uid())
)
WITH CHECK (
    owner_id = (SELECT auth.uid())
);

-- Automatically update the modified timestamp

CREATE OR REPLACE FUNCTION public.set_business_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$;

CREATE TRIGGER business_updated_at
BEFORE UPDATE ON public.businesses
FOR EACH ROW
EXECUTE FUNCTION public.set_business_updated_at();
