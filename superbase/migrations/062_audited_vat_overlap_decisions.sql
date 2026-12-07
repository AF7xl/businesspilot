-- Immutable reconciliation decisions for within-file VAT overlaps only.
-- Does not authorize any expense posting or bypass the existing import guard.
BEGIN;
CREATE TABLE public.business_vat_overlap_decisions (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 business_id uuid NOT NULL REFERENCES public.businesses(id),
 decided_by uuid NOT NULL REFERENCES auth.users(id),
 source_hash text NOT NULL CHECK(source_hash ~ '^[0-9a-f]{32}$'),
 basis text NOT NULL CHECK(basis IN('net','gross')),
 source_row integer NOT NULL CHECK(source_row BETWEEN 2 AND 101),
 matching_source_row integer NOT NULL CHECK(matching_source_row BETWEEN 2 AND 101),
 external_id text NOT NULL CHECK(length(external_id) BETWEEN 1 AND 120),
 matching_external_id text NOT NULL CHECK(length(matching_external_id) BETWEEN 1 AND 120),
 decision text NOT NULL CHECK(decision IN('separate_purchase','confirmed_duplicate','needs_review')),
 reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 15 AND 500),
 evidence_reference text CHECK(evidence_reference IS NULL OR length(evidence_reference) BETWEEN 5 AND 160),
 created_at timestamptz NOT NULL DEFAULT now(),
 CHECK(source_row<>matching_source_row),
 CHECK(decision<>'separate_purchase' OR evidence_reference IS NOT NULL)
);
CREATE INDEX idx_bp_vat_decision_source ON public.business_vat_overlap_decisions
 (business_id,source_hash,basis,created_at DESC,id DESC);
ALTER TABLE public.business_vat_overlap_decisions ENABLE ROW LEVEL SECURITY;
CREATE POLICY vat_overlap_owner_read ON public.business_vat_overlap_decisions
 FOR SELECT TO authenticated USING(
 EXISTS(SELECT 1 FROM public.businesses b
 WHERE b.id=business_id AND b.owner_id=(SELECT auth.uid())));
REVOKE ALL ON public.business_vat_overlap_decisions FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.business_vat_overlap_decisions TO authenticated;

CREATE FUNCTION public.save_business_vat_overlap_decision(
 p_business_id uuid,p_rows jsonb,p_basis text,
 p_row integer,p_match_row integer,p_decision text,
 p_reason text,p_evidence_reference text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE
 v_owner uuid;v_preflight jsonb;v_match boolean:=false;
 v_row jsonb;v_match_item jsonb;v_decision_id uuid;v_source_hash text;
 v_c text;v_reference text;
BEGIN
 SELECT owner_id INTO v_owner FROM public.businesses
 WHERE id=p_business_id FOR UPDATE;
 IF auth.uid() IS NULL OR v_owner IS DISTINCT FROM auth.uid() THEN
   RAISE EXCEPTION 'Business access denied' USING ERRCODE='42501';
 END IF;
 IF jsonb_typeof(p_rows) IS DISTINCT FROM 'array'
  OR jsonb_array_length(p_rows) NOT BETWEEN 2 AND 100
  OR p_basis NOT IN('net','gross')
  OR p_row NOT BETWEEN 2 AND jsonb_array_length(p_rows)+1
  OR p_match_row NOT BETWEEN 2 AND jsonb_array_length(p_rows)+1
  OR p_row=p_match_row
  OR p_decision NOT IN('separate_purchase','confirmed_duplicate','needs_review')
  OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 15 AND 500
  OR (p_evidence_reference IS NOT NULL AND
     length(btrim(p_evidence_reference)) NOT BETWEEN 5 AND 160)
  OR (p_decision='separate_purchase'
     AND length(btrim(coalesce(p_evidence_reference,''))) NOT BETWEEN 5 AND 160)
 THEN
  RAISE EXCEPTION 'Invalid reconciliation decision' USING ERRCODE='22023';
 END IF;
 -- Important: independently recompute the candidate from the *complete*
 -- supplied normalized rows. Never accept row numbers asserted by the UI.
 v_preflight:=public.preview_business_vat_expense_import(p_business_id,p_rows,p_basis);
 SELECT EXISTS(
  SELECT 1 FROM jsonb_array_elements(v_preflight->'possible_overlaps') x
  WHERE x->>'code'='possible_within_file_overlap'
    AND (x->>'row')::integer=p_row
    AND (x->>'matching_source_row')::integer=p_match_row
 ) INTO v_match;
 IF NOT v_match THEN
  RAISE EXCEPTION 'These rows are not a verified same-file candidate'
    USING ERRCODE='22023';
 END IF;
 v_row:=p_rows->(p_row-2);
 v_match_item:=p_rows->(p_match_row-2);
 v_source_hash:=md5(p_rows::text);
 v_reference:=nullif(btrim(coalesce(p_evidence_reference,'')),'');
 INSERT INTO public.business_vat_overlap_decisions(
  business_id,decided_by,source_hash,basis,source_row,matching_source_row,
  external_id,matching_external_id,decision,reason,evidence_reference)
 VALUES(p_business_id,auth.uid(),v_source_hash,p_basis,p_row,p_match_row,
  v_row->>'external_id',v_match_item->>'external_id',p_decision,
  btrim(p_reason),v_reference)
 RETURNING id INTO v_decision_id;
 RETURN jsonb_build_object('success',true,'decision_id',v_decision_id,
  'decision',p_decision,'source_row',p_row,'matching_source_row',p_match_row,
  'financial_records_posted',0,'requires_import_approval',true,
  'evidence_recorded',v_reference IS NOT NULL);
END
$fn$;

CREATE FUNCTION public.get_business_vat_overlap_decisions(
 p_business_id uuid,p_rows jsonb,p_basis text
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_decisions jsonb;
BEGIN
 IF auth.uid() IS NULL OR p_business_id IS NULL OR
 NOT EXISTS(SELECT 1 FROM public.businesses
  WHERE id=p_business_id AND owner_id=auth.uid()) THEN
  RAISE EXCEPTION 'Business access denied' USING ERRCODE='42501';
 END IF;
 IF jsonb_typeof(p_rows) IS DISTINCT FROM 'array'
  OR jsonb_array_length(p_rows) NOT BETWEEN 1 AND 100
  OR p_basis NOT IN('net','gross') THEN
  RAISE EXCEPTION 'Invalid review request' USING ERRCODE='22023';
 END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object(
   'id',z.id,'source_row',z.source_row,
   'matching_source_row',z.matching_source_row,'decision',z.decision,
   'reason',z.reason,'evidence_reference',z.evidence_reference,
   'created_at',z.created_at) ORDER BY z.created_at DESC,z.id DESC),'[]'::jsonb)
 INTO v_decisions FROM (
  SELECT DISTINCT ON(source_row,matching_source_row) *
  FROM public.business_vat_overlap_decisions
  WHERE business_id=p_business_id AND source_hash=md5(p_rows::text)
    AND basis=p_basis
  ORDER BY source_row,matching_source_row,created_at DESC,id DESC
 ) z;
 RETURN jsonb_build_object('success',true,'read_only',true,'database_writes',0,
  'decisions',v_decisions,'financial_records_posted',0);
END
$fn$;
REVOKE ALL ON FUNCTION public.save_business_vat_overlap_decision(
 uuid,jsonb,text,integer,integer,text,text,text)
 FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.get_business_vat_overlap_decisions(uuid,jsonb,text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.save_business_vat_overlap_decision(
 uuid,jsonb,text,integer,integer,text,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_business_vat_overlap_decisions(
 uuid,jsonb,text) TO authenticated;
COMMIT;
