-- Milestone 2: immutable, owner-confirmed row corrections and safe analysis.
-- No financial ledger posting, destructive schema changes, or production data edits.
BEGIN;
CREATE TABLE public.business_dataset_correction_batches (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id),
  review_id uuid NOT NULL REFERENCES public.business_dataset_reviews(id) ON DELETE CASCADE,
  reviewed_by uuid NOT NULL REFERENCES auth.users(id),
  corrections jsonb NOT NULL,
  cleaned_rows jsonb NOT NULL,
  issues jsonb NOT NULL,
  accepted_rows integer NOT NULL CHECK(accepted_rows>=0),
  quarantined_rows integer NOT NULL CHECK(quarantined_rows>=0),
  duplicate_rows integer NOT NULL CHECK(duplicate_rows>=0),
  correction_hash text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(review_id,correction_hash)
);
CREATE INDEX idx_bp_correction_review ON public.business_dataset_correction_batches
  (review_id,created_at DESC,id DESC);
CREATE INDEX idx_bp_correction_business ON public.business_dataset_correction_batches
  (business_id,created_at DESC);
ALTER TABLE public.business_dataset_correction_batches ENABLE ROW LEVEL SECURITY;
CREATE POLICY bp_correction_owner_read ON public.business_dataset_correction_batches
  FOR SELECT TO authenticated
  USING(EXISTS(SELECT 1 FROM public.businesses b
    WHERE b.id=business_id AND b.owner_id=(select auth.uid())));
REVOKE ALL ON public.business_dataset_correction_batches FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.business_dataset_correction_batches TO authenticated;

-- Return a single owner-scoped review and the latest correction snapshot.
-- No cross-business IDs can be used to read data.
CREATE FUNCTION public.get_business_dataset_review_detail(
 p_business_id uuid,p_review_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $f$
DECLARE v_review public.business_dataset_reviews%ROWTYPE;
 v_columns jsonb;v_batch public.business_dataset_correction_batches%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(
  SELECT 1 FROM public.businesses b
  WHERE b.id=p_business_id AND b.owner_id=auth.uid()) THEN
  RAISE EXCEPTION 'Business access denied' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_review FROM public.business_dataset_reviews r
  WHERE r.id=p_review_id AND r.business_id=p_business_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Review not found' USING ERRCODE='22023'; END IF;
 SELECT d.column_names INTO v_columns FROM public.business_uploaded_datasets d
  WHERE d.id=v_review.dataset_id AND d.business_id=p_business_id;
 SELECT * INTO v_batch FROM public.business_dataset_correction_batches c
  WHERE c.review_id=p_review_id AND c.business_id=p_business_id
  ORDER BY c.created_at DESC,c.id DESC LIMIT 1;
 RETURN jsonb_build_object(
  'success',true,'read_only',true,'database_writes',0,
  'review_id',v_review.id,'dataset_kind',v_review.dataset_kind,
  'column_names',v_columns,'column_roles',v_review.column_roles,
  'decimal_convention',v_review.decimal_convention,
  'rows',coalesce(v_batch.cleaned_rows,v_review.normalized_rows),
  'issues',coalesce(v_batch.issues,v_review.issues),
  'accepted_rows',coalesce(v_batch.accepted_rows,v_review.accepted_rows),
  'quarantined_rows',coalesce(v_batch.quarantined_rows,v_review.quarantined_rows),
  'duplicate_rows',coalesce(v_batch.duplicate_rows,v_review.duplicate_rows),
  'current_corrections',coalesce(v_batch.corrections,'[]'::jsonb),
  'revision_id',v_batch.id,
  'no_financial_posting',true);
END
$f$;

-- New correction set is a full, explicit replacement snapshot of edits.
-- Recompute from the original review every time; do not chain mutable edits.
CREATE FUNCTION public.save_business_dataset_corrections(
 p_business_id uuid,p_review_id uuid,p_corrections jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE
 v_review public.business_dataset_reviews%ROWTYPE;
 v_old public.business_dataset_correction_batches%ROWTYPE;
 v_width integer;v_count integer;v_item jsonb;v_canon jsonb:='[]'::jsonb;
 v_row_number integer;v_col integer;v_value text;v_key text;
 v_modified jsonb;v_original jsonb;v_source jsonb;v_row jsonb;v_output jsonb;
 v_bad boolean;v_seen text[]:='{}';v_sig text;v_errors jsonb:='[]'::jsonb;
 v_row_errors jsonb;v_issue jsonb;v_roles jsonb;v_role text;
 v_number text;v_decimal text;v_i integer;v_j integer;
 v_accepted integer:=0;v_quarantined integer:=0;v_duplicates integer:=0;
 v_clean jsonb:='[]'::jsonb;v_hash text;v_id uuid;
BEGIN
 IF auth.uid() IS NULL OR p_business_id IS NULL OR p_review_id IS NULL
  OR NOT EXISTS(SELECT 1 FROM public.businesses b
   WHERE b.id=p_business_id AND b.owner_id=auth.uid() FOR UPDATE) THEN
  RAISE EXCEPTION 'Business access denied' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_review FROM public.business_dataset_reviews r
  WHERE r.id=p_review_id AND r.business_id=p_business_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Review not found in business' USING ERRCODE='42501'; END IF;
 IF jsonb_typeof(p_corrections) IS DISTINCT FROM 'array'
    OR jsonb_array_length(p_corrections)>100 THEN
  RAISE EXCEPTION 'Invalid correction set' USING ERRCODE='22023';
 END IF;
 v_count:=jsonb_array_length(v_review.normalized_rows);
 v_width:=jsonb_array_length(v_review.column_roles);
 IF v_count NOT BETWEEN 1 AND 100 OR v_width NOT BETWEEN 3 AND 40 THEN
  RAISE EXCEPTION 'Unsupported source size' USING ERRCODE='22023';
 END IF;
 -- Each entry {row:source_row_number,column:0-based_index,value:text}.
 -- Strict keys/values and uniqueness prevent ambiguous overwrite order.
 FOR v_item IN SELECT value FROM jsonb_array_elements(p_corrections) LOOP
  IF jsonb_typeof(v_item)<>'object'
    OR (SELECT count(*) FROM jsonb_object_keys(v_item))<>3
    OR NOT (v_item ? 'row' AND v_item ? 'column' AND v_item ? 'value')
    OR jsonb_typeof(v_item->'row')<>'number'
    OR jsonb_typeof(v_item->'column')<>'number'
    OR jsonb_typeof(v_item->'value')<>'string'
    OR (v_item->>'row') !~ '^[0-9]{1,3}$'
    OR (v_item->>'column') !~ '^[0-9]{1,2}$' THEN
    RAISE EXCEPTION 'Correction has invalid fields' USING ERRCODE='22023';
  END IF;
  v_row_number:=(v_item->>'row')::integer;
  v_col:=(v_item->>'column')::integer;
  v_value:=v_item->>'value';
  IF v_row_number NOT BETWEEN 2 AND v_count+1 OR v_col<0 OR v_col>=v_width
    OR length(v_value)>1000 OR left(ltrim(v_value),1)='=' THEN
    RAISE EXCEPTION 'Correction out of bounds or unsafe' USING ERRCODE='22023';
  END IF;
  v_key:=v_row_number::text||':'||v_col::text;
  IF EXISTS(SELECT 1 FROM jsonb_array_elements(v_canon) q
    WHERE (q->>'row')::integer=v_row_number AND (q->>'column')::integer=v_col) THEN
    RAISE EXCEPTION 'Duplicate correction target' USING ERRCODE='22023';
  END IF;
  v_canon:=v_canon||jsonb_build_array(jsonb_build_object(
    'row',v_row_number,'column',v_col,'value',v_value));
 END LOOP;
 -- Canonical ordering makes retries idempotent regardless of submitted order.
 SELECT coalesce(jsonb_agg(x.obj ORDER BY (x.obj->>'row')::integer,
   (x.obj->>'column')::integer),'[]'::jsonb) INTO v_canon
 FROM jsonb_array_elements(v_canon) x(obj);
 v_hash:=md5(jsonb_build_object('review',v_review.id,'edits',v_canon)::text);
 SELECT * INTO v_old FROM public.business_dataset_correction_batches c
   WHERE c.review_id=p_review_id AND c.correction_hash=v_hash;
 IF FOUND THEN
  RETURN jsonb_build_object('success',true,'already_saved',true,
   'correction_id',v_old.id,'accepted_rows',v_old.accepted_rows,
   'quarantined_rows',v_old.quarantined_rows,'duplicate_rows',v_old.duplicate_rows,
   'no_financial_posting',true);
 END IF;
 v_decimal:=v_review.decimal_convention;
 v_roles:=v_review.column_roles;
 FOR v_i IN 0..v_count-1 LOOP
  v_original:=v_review.normalized_rows->v_i;
  v_source:=v_original->'values';
  v_modified:='[]'::jsonb;v_row_errors:='[]'::jsonb;v_bad:=false;
  FOR v_j IN 0..v_width-1 LOOP
   v_value:=coalesce(v_source->>v_j,'');
   SELECT q->>'value' INTO v_number
     FROM jsonb_array_elements(v_canon) q
     WHERE (q->>'row')::integer=v_i+2 AND (q->>'column')::integer=v_j;
   IF FOUND THEN v_value:=v_number; END IF;
   v_value:=btrim(v_value);v_number:=NULL;
   v_role:=v_roles->>v_j;
   IF v_value<>'' AND v_role IN ('money','quantity') THEN
    IF v_decimal='dot' THEN
     IF v_value ~ '^-?([0-9]+|[1-9][0-9]{0,2}(,[0-9]{3})+)(\.[0-9]{1,4})?$' THEN
      v_number:=replace(v_value,',','');
     END IF;
    ELSE
     IF v_value ~ '^-?([0-9]+|[1-9][0-9]{0,2}(\.[0-9]{3})+)(,[0-9]{1,4})?$' THEN
      v_number:=replace(replace(v_value,'.',''),',','.');
     END IF;
    END IF;
    IF v_number IS NULL OR length(v_number)>22
      OR length(split_part(v_number,'.',1))>16 THEN
     v_bad:=true;
     v_row_errors:=v_row_errors||jsonb_build_array(jsonb_build_object(
       'column_index',v_j,'code','invalid_number',
       'message','Enter a number using the selected decimal convention'));
    ELSE
     v_value:=v_number;
    END IF;
   END IF;
   v_modified:=v_modified||jsonb_build_array(v_value);
  END LOOP;
  -- Compare normalized full rows after edits to detect new duplicate collisions.
  v_sig:=md5(v_modified::text);
  IF v_sig=ANY(v_seen) THEN
   v_bad:=true;v_duplicates:=v_duplicates+1;
   v_row_errors:=v_row_errors||jsonb_build_array(jsonb_build_object(
     'column_index',-1,'code','duplicate_row',
     'message','This row repeats another normalized row'));
  END IF;
  v_seen:=array_append(v_seen,v_sig);
  IF v_bad THEN v_quarantined:=v_quarantined+1;
  ELSE v_accepted:=v_accepted+1;END IF;
  v_clean:=v_clean||jsonb_build_array(jsonb_build_object(
    'source_row',v_i+2,'values',v_modified,
    'status',CASE WHEN v_bad THEN 'quarantined' ELSE 'reviewed' END));
  IF jsonb_array_length(v_row_errors)>0 THEN
   v_errors:=v_errors||jsonb_build_array(jsonb_build_object(
    'row',v_i+2,'issues',v_row_errors));
  END IF;
 END LOOP;
 INSERT INTO public.business_dataset_correction_batches
  (business_id,review_id,reviewed_by,corrections,cleaned_rows,issues,
   accepted_rows,quarantined_rows,duplicate_rows,correction_hash)
 VALUES(p_business_id,p_review_id,auth.uid(),v_canon,v_clean,v_errors,
  v_accepted,v_quarantined,v_duplicates,v_hash) RETURNING id INTO v_id;
 RETURN jsonb_build_object('success',true,'already_saved',false,
   'correction_id',v_id,'accepted_rows',v_accepted,
   'quarantined_rows',v_quarantined,'duplicate_rows',v_duplicates,
   'no_financial_posting',true);
END
$f$;

REVOKE ALL ON FUNCTION public.get_business_dataset_review_detail(uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.save_business_dataset_corrections(uuid,uuid,jsonb)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_business_dataset_review_detail(uuid,uuid)
 TO authenticated;
GRANT EXECUTE ON FUNCTION public.save_business_dataset_corrections(uuid,uuid,jsonb)
 TO authenticated;
COMMIT;
