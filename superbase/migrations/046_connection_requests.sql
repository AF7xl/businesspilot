-- Feature 046A: owner-scoped requests for additional software.
-- This records demand, NOT a connected integration or an authorization credential.
BEGIN;
CREATE TABLE IF NOT EXISTS public.business_integration_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id),
  requested_by uuid NOT NULL REFERENCES auth.users(id),
  provider_code text NOT NULL CHECK (provider_code ~ '^[a-z0-9_]{2,40}$'),
  software_name text CHECK (software_name IS NULL OR length(software_name) <= 100),
  requested_at timestamptz NOT NULL DEFAULT now(),
  status text NOT NULL DEFAULT 'requested' CHECK (status IN ('requested','reviewing','closed'))
);
CREATE INDEX IF NOT EXISTS idx_bp_integration_requests_biz_date
  ON public.business_integration_requests (business_id, requested_at DESC);

ALTER TABLE public.business_integration_requests ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS bp_integration_requests_owner_select
  ON public.business_integration_requests;
CREATE POLICY bp_integration_requests_owner_select
 ON public.business_integration_requests FOR SELECT TO authenticated
 USING (EXISTS (SELECT 1 FROM public.businesses b
  WHERE b.id=business_id AND b.owner_id=(select auth.uid())));

REVOKE ALL ON public.business_integration_requests
 FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.business_integration_requests TO authenticated;

CREATE OR REPLACE FUNCTION public.request_business_integration(
  p_business_id uuid,p_provider_code text,p_software_name text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path=''
AS $func$
DECLARE
 v_owner uuid;
 v_code text:=lower(btrim(coalesce(p_provider_code,'')));
 v_name text:=nullif(btrim(coalesce(p_software_name,'')),'');
 v_existing uuid;
 v_new uuid;
BEGIN
 IF p_business_id IS NULL OR v_code !~ '^[a-z0-9_]{2,40}$'
   OR length(coalesce(v_name,''))>100
   OR (v_code='other' AND v_name IS NULL)
   OR v_name ~* '(password|secret|token|api[ _-]?key)' THEN
    RAISE EXCEPTION 'Invalid software request. Do not include credentials.'
      USING ERRCODE='22023';
 END IF;
 -- Serialize owner requests on their business to enforce dedup and rate-limit.
 SELECT owner_id INTO v_owner FROM public.businesses
   WHERE id=p_business_id FOR UPDATE;
 IF auth.uid() IS NULL OR v_owner IS DISTINCT FROM auth.uid() THEN
   RAISE EXCEPTION 'Business access denied' USING ERRCODE='42501';
 END IF;
 SELECT r.id INTO v_existing FROM public.business_integration_requests r
   WHERE r.business_id=p_business_id
   AND r.provider_code=v_code
   AND r.software_name IS NOT DISTINCT FROM v_name
   AND r.status IN ('requested','reviewing')
   ORDER BY r.requested_at DESC LIMIT 1;
 IF v_existing IS NOT NULL THEN
   RETURN jsonb_build_object('success',true,'already_requested',true,
      'request_id',v_existing);
 END IF;
 IF (SELECT count(*) FROM public.business_integration_requests
     WHERE business_id=p_business_id AND requested_at>now()-interval '1 day')>=5 THEN
   RAISE EXCEPTION 'Too many requests today. Try again tomorrow.'
     USING ERRCODE='22023';
 END IF;
 INSERT INTO public.business_integration_requests(
   business_id,requested_by,provider_code,software_name)
 VALUES(p_business_id,auth.uid(),v_code,v_name)
 RETURNING id INTO v_new;
 RETURN jsonb_build_object('success',true,'already_requested',false,
   'request_id',v_new);
END;
$func$;
REVOKE ALL ON FUNCTION public.request_business_integration(uuid,text,text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.request_business_integration(uuid,text,text)
 TO authenticated;
COMMIT;