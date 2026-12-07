-- Make reviewed dataset history and coverage reflect latest correction revision.
-- No changes to source uploads, canonical ledgers, or historical review snapshots.
BEGIN;
CREATE OR REPLACE FUNCTION public.get_business_dataset_reviews(p_business_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $f$
DECLARE v_data jsonb;
BEGIN
 IF auth.uid() IS NULL OR p_business_id IS NULL
    OR NOT EXISTS(SELECT 1 FROM public.businesses b
       WHERE b.id=p_business_id AND b.owner_id=auth.uid()) THEN
  RAISE EXCEPTION 'Business access denied' USING ERRCODE='42501';
 END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object(
   'id',r.id,'dataset_id',r.dataset_id,'file_name',d.file_name,
   'sheet_name',d.sheet_name,'dataset_kind',r.dataset_kind,
   'mapping_version',r.mapping_version,
   'accepted_rows',coalesce(c.accepted_rows,r.accepted_rows),
   'quarantined_rows',coalesce(c.quarantined_rows,r.quarantined_rows),
   'duplicate_rows',coalesce(c.duplicate_rows,r.duplicate_rows),
   'decimal_convention',r.decimal_convention,
   'column_roles',r.column_roles,'issues',coalesce(c.issues,r.issues),
   'created_at',r.created_at,'latest_correction_at',c.created_at,
   'correction_id',c.id,'sample',coalesce((
      SELECT jsonb_agg(z.value ORDER BY z.ord)
      FROM jsonb_array_elements(coalesce(c.cleaned_rows,r.normalized_rows))
         WITH ORDINALITY AS z(value,ord)
      WHERE z.ord<=3),'[]'::jsonb))
   ORDER BY r.created_at DESC,r.id DESC),'[]'::jsonb) INTO v_data
 FROM (SELECT * FROM public.business_dataset_reviews
   WHERE business_id=p_business_id ORDER BY created_at DESC,id DESC LIMIT 25) r
 JOIN public.business_uploaded_datasets d
   ON d.id=r.dataset_id AND d.business_id=r.business_id
 LEFT JOIN LATERAL(
   SELECT c.id,c.created_at,c.accepted_rows,c.quarantined_rows,
     c.duplicate_rows,c.issues,c.cleaned_rows
   FROM public.business_dataset_correction_batches c
   WHERE c.review_id=r.id AND c.business_id=r.business_id
   ORDER BY c.created_at DESC,c.id DESC LIMIT 1
 ) c ON true;
 RETURN jsonb_build_object('success',true,'read_only',true,
  'database_writes',0,'reviews',v_data,
  'note','Reviewed source counts only; financial posting not performed.');
END
$f$;
COMMIT;
