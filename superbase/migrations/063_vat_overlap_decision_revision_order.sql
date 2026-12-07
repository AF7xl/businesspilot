-- Monotonic audit revision preserves actual decision order even when
-- multiple decisions share a transaction timestamp.
BEGIN;
ALTER TABLE public.business_vat_overlap_decisions
 ADD COLUMN revision bigint GENERATED ALWAYS AS IDENTITY;
CREATE UNIQUE INDEX idx_bp_vat_decision_revision
 ON public.business_vat_overlap_decisions(revision);
CREATE OR REPLACE FUNCTION public.get_business_vat_overlap_decisions(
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
   'id',z.id,'revision',z.revision,'source_row',z.source_row,
   'matching_source_row',z.matching_source_row,'decision',z.decision,
   'reason',z.reason,'evidence_reference',z.evidence_reference,
   'created_at',z.created_at) ORDER BY z.revision DESC),'[]'::jsonb)
 INTO v_decisions FROM (
  SELECT DISTINCT ON(source_row,matching_source_row) *
  FROM public.business_vat_overlap_decisions
  WHERE business_id=p_business_id AND source_hash=md5(p_rows::text)
    AND basis=p_basis
  ORDER BY source_row,matching_source_row,revision DESC
 ) z;
 RETURN jsonb_build_object('success',true,'read_only',true,'database_writes',0,
  'decisions',v_decisions,'financial_records_posted',0);
END
$fn$;
COMMIT;
