-- Milestone 2: only remove insignificant four-decimal binary-float tails.
-- Additive behavior patch; original datasets and canonical ledgers untouched.
BEGIN;
-- Lossless spreadsheet floating-point tail normalization. Never post financial
-- transactions from this review layer. Accept long fractions ONLY when the
-- exact PostgreSQL numeric value differs by <= 0.0000000001 from 4dp.
CREATE OR REPLACE FUNCTION public.bp_normalize_source_decimal(
 p_value text,p_convention text
) RETURNS text LANGUAGE plpgsql IMMUTABLE STRICT SET search_path=''
AS $helper$
DECLARE v_unsigned text;v_canonical text;v_fraction text;
 v_numeric numeric;v_rounded numeric;
BEGIN
 IF length(p_value)>55 OR p_convention NOT IN('dot','comma') THEN RETURN NULL; END IF;
 v_unsigned:=p_value;
 IF p_convention='dot' THEN
   IF v_unsigned !~ '^-?([0-9]+|[1-9][0-9]{0,2}(,[0-9]{3})+)(\.[0-9]{1,20})?$' THEN
     RETURN NULL;
   END IF;
   v_canonical:=replace(v_unsigned,',','');
 ELSE
   IF v_unsigned !~ '^-?([0-9]+|[1-9][0-9]{0,2}(\.[0-9]{3})+)(,[0-9]{1,20})?$' THEN
     RETURN NULL;
   END IF;
   v_canonical:=replace(replace(v_unsigned,'.',''),',','.');
 END IF;
 IF length(split_part(ltrim(v_canonical,'-'),'.',1))>15 THEN RETURN NULL; END IF;
 v_fraction:=split_part(v_canonical,'.',2);
 IF length(v_fraction)<=4 THEN RETURN v_canonical; END IF;
 v_numeric:=v_canonical::numeric;
 v_rounded:=round(v_numeric,4);
 IF abs(v_numeric-v_rounded)>0.0000000001::numeric THEN RETURN NULL; END IF;
 RETURN v_rounded::text;
END;
$helper$;
REVOKE ALL ON FUNCTION public.bp_normalize_source_decimal(text,text)
  FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.save_business_dataset_review(
  p_business_id uuid, p_dataset_id uuid, p_dataset_kind text,
  p_decimal_convention text, p_column_roles jsonb
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $func$
DECLARE
  v_source public.business_uploaded_datasets%ROWTYPE;
  v_review public.business_dataset_reviews%ROWTYPE;
  v_roles text[]:=ARRAY['date','identifier','description','money','quantity',
    'customer','supplier','product','status','currency','unknown'];
  v_unique text[]:=ARRAY['date','currency','customer','supplier','status'];
  v_kinds text[]:=ARRAY['sales','expenses','quotations','invoices','payments',
    'refunds','inventory','purchaseOrders','customers','projects','attendance','unknown'];
  v_names text[]:=ARRAY[]::text[];
  v_mapped_roles text[]:=ARRAY[]::text[];
  v_i integer; v_j integer; v_width integer; v_count integer;
  v_col text; v_role text; v_row jsonb; v_cell text; v_out jsonb;
  v_clean jsonb:='[]'::jsonb; v_errors jsonb:='[]'::jsonb;
  v_row_issues jsonb; v_bad boolean; v_accepted integer:=0;
  v_quarantined integer:=0; v_duplicates integer:=0; v_seen text[]:=ARRAY[]::text[];
  v_signature text; v_hash text; v_decimal text; v_numeric text;
BEGIN
  -- Lock source and owner row so concurrent retries/ownership changes serialize.
  IF auth.uid() IS NULL OR p_business_id IS NULL OR p_dataset_id IS NULL
    OR NOT EXISTS (
      SELECT 1 FROM public.businesses b
      WHERE b.id=p_business_id AND b.owner_id=auth.uid()
      FOR UPDATE
    ) THEN
    RAISE EXCEPTION 'Business access denied' USING ERRCODE='42501';
  END IF;
  SELECT * INTO v_source FROM public.business_uploaded_datasets
    WHERE id=p_dataset_id AND business_id=p_business_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Dataset not found in this business' USING ERRCODE='42501';
  END IF;
  IF p_dataset_kind IS NULL OR NOT (p_dataset_kind=ANY(v_kinds))
    OR p_decimal_convention IS NULL
    OR p_decimal_convention NOT IN ('dot','comma')
    OR jsonb_typeof(p_column_roles) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Invalid mapping settings' USING ERRCODE='22023';
  END IF;
  v_width:=jsonb_array_length(v_source.column_names);
  v_count:=jsonb_array_length(v_source.data_rows);
  IF jsonb_array_length(p_column_roles)<>v_width OR v_width NOT BETWEEN 3 AND 40
    OR v_count NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Mapping length does not match source' USING ERRCODE='22023';
  END IF;
  FOR v_i IN 0..v_width-1 LOOP
    IF jsonb_typeof(p_column_roles->v_i) IS DISTINCT FROM 'string' THEN
      RAISE EXCEPTION 'Non-string mapping role' USING ERRCODE='22023';
    END IF;
    v_role:=p_column_roles->>v_i;
    IF NOT (v_role=ANY(v_roles)) THEN
      RAISE EXCEPTION 'Unsupported mapping role' USING ERRCODE='22023';
    END IF;
    v_mapped_roles:=array_append(v_mapped_roles,v_role);
    IF v_role=ANY(v_unique) THEN
      IF v_role=ANY(v_names) THEN
        RAISE EXCEPTION 'Conflicting mapping roles' USING ERRCODE='22023';
      END IF;
      v_names:=array_append(v_names,v_role);
    END IF;
  END LOOP;
  -- A source hash and mapping hash guard idempotent retries and replay.
  v_hash:=md5(jsonb_build_object('source',v_source.payload_hash,
    'kind',p_dataset_kind,'decimal',p_decimal_convention,
    'roles',p_column_roles,'mapping_version',1)::text);
  SELECT * INTO v_review FROM public.business_dataset_reviews
    WHERE dataset_id=p_dataset_id AND mapping_hash=v_hash;
  IF FOUND THEN
    RETURN jsonb_build_object('success',true,'already_reviewed',true,
      'review_id',v_review.id,'accepted_rows',v_review.accepted_rows,
      'quarantined_rows',v_review.quarantined_rows,
      'duplicate_rows',v_review.duplicate_rows);
  END IF;
  FOR v_i IN 0..v_count-1 LOOP
    v_row:=v_source.data_rows->v_i;
    v_bad:=false; v_out:='[]'::jsonb; v_row_issues:='[]'::jsonb;
    IF jsonb_typeof(v_row)<>'array' OR jsonb_array_length(v_row)<>v_width THEN
      RAISE EXCEPTION 'Source shape has changed' USING ERRCODE='22023';
    END IF;
    v_signature:=md5(v_row::text);
    IF v_signature=ANY(v_seen) THEN
      v_bad:=true;
      v_duplicates:=v_duplicates+1;
      v_row_issues:=v_row_issues||jsonb_build_array(jsonb_build_object(
        'column','*','code','duplicate_row',
        'message','Exact repeated row requires review'));
    END IF;
    v_seen:=array_append(v_seen,v_signature);
    FOR v_j IN 0..v_width-1 LOOP
      v_cell:=btrim(coalesce(v_row->>v_j,''));
      v_role:=v_mapped_roles[v_j+1];
      v_col:=v_source.column_names->>v_j;
      IF v_cell<>'' AND v_role IN ('money','quantity') THEN
        v_numeric:=public.bp_normalize_source_decimal(v_cell,p_decimal_convention);
        IF v_numeric IS NULL THEN
          v_bad:=true;
          v_row_issues:=v_row_issues||jsonb_build_array(jsonb_build_object(
            'column',v_col,'code','invalid_number',
            'message','Invalid or ambiguous number for selected format'));
          v_out:=v_out||jsonb_build_array(v_cell);
        ELSE
          v_out:=v_out||jsonb_build_array(v_numeric);
        END IF;
      ELSE
        v_out:=v_out||jsonb_build_array(v_cell);
      END IF;
    END LOOP;
    IF v_bad THEN v_quarantined:=v_quarantined+1;
    ELSE v_accepted:=v_accepted+1;
    END IF;
    v_clean:=v_clean||jsonb_build_array(jsonb_build_object(
      'source_row',v_i+2,'status',CASE WHEN v_bad THEN 'quarantined' ELSE 'reviewed' END,
      'values',v_out));
    IF jsonb_array_length(v_row_issues)>0 THEN
      v_errors:=v_errors||jsonb_build_array(jsonb_build_object(
        'row',v_i+2,'issues',v_row_issues));
    END IF;
  END LOOP;
  INSERT INTO public.business_dataset_reviews
    (business_id,dataset_id,reviewed_by,dataset_kind,decimal_convention,
    column_roles,normalized_rows,issues,mapping_hash,source_hash,
    accepted_rows,quarantined_rows,duplicate_rows)
  VALUES
    (p_business_id,p_dataset_id,auth.uid(),p_dataset_kind,p_decimal_convention,
    p_column_roles,v_clean,v_errors,v_hash,v_source.payload_hash,
    v_accepted,v_quarantined,v_duplicates)
  RETURNING * INTO v_review;
  RETURN jsonb_build_object('success',true,'already_reviewed',false,
    'review_id',v_review.id,'accepted_rows',v_accepted,
    'quarantined_rows',v_quarantined,'duplicate_rows',v_duplicates);
END;
$func$;

CREATE OR REPLACE FUNCTION public.save_business_dataset_corrections(
 p_business_id uuid,p_review_id uuid,p_corrections jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE
 v_review public.business_dataset_reviews%ROWTYPE;
 v_dataset public.business_uploaded_datasets%ROWTYPE;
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
 SELECT * INTO v_dataset FROM public.business_uploaded_datasets d
   WHERE d.id=v_review.dataset_id AND d.business_id=p_business_id FOR UPDATE;
 IF NOT FOUND OR v_dataset.payload_hash IS DISTINCT FROM v_review.source_hash THEN
  RAISE EXCEPTION 'Original source no longer matches review' USING ERRCODE='22023';
 END IF;
 IF jsonb_typeof(p_corrections) IS DISTINCT FROM 'array'
    OR jsonb_array_length(p_corrections)>100 THEN
  RAISE EXCEPTION 'Invalid correction set' USING ERRCODE='22023';
 END IF;
 v_count:=jsonb_array_length(v_dataset.data_rows);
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
  v_source:=v_dataset.data_rows->v_i;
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
    v_number:=public.bp_normalize_source_decimal(v_value,v_decimal);
    IF v_number IS NULL THEN
     v_bad:=true;
     v_row_errors:=v_row_errors||jsonb_build_array(jsonb_build_object(
       'column_index',v_j,'code','invalid_number',
       'message','Invalid number or meaningful precision beyond four decimals'));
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

COMMIT;
