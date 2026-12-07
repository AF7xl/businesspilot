-- Milestone 2: versioned, tenant-isolated, reversible dataset review.
-- Does NOT post to canonical sales, expenses, cash, tax, invoices or quotations.
BEGIN;
CREATE TABLE public.business_dataset_reviews (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id),
  dataset_id uuid NOT NULL REFERENCES public.business_uploaded_datasets(id) ON DELETE CASCADE,
  reviewed_by uuid NOT NULL REFERENCES auth.users(id),
  dataset_kind text NOT NULL CHECK (dataset_kind IN
    ('sales','expenses','quotations','invoices','payments','refunds','inventory',
     'purchaseOrders','customers','projects','attendance','unknown')),
  decimal_convention text NOT NULL CHECK (decimal_convention IN ('dot','comma')),
  column_roles jsonb NOT NULL,
  normalized_rows jsonb NOT NULL,
  issues jsonb NOT NULL,
  mapping_hash text NOT NULL,
  source_hash text NOT NULL,
  mapping_version integer NOT NULL DEFAULT 1 CHECK (mapping_version=1),
  accepted_rows integer NOT NULL DEFAULT 0,
  quarantined_rows integer NOT NULL DEFAULT 0,
  duplicate_rows integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (dataset_id,mapping_hash),
  CHECK (accepted_rows>=0 AND quarantined_rows>=0 AND duplicate_rows>=0)
);
CREATE INDEX idx_business_dataset_reviews_tenant ON
  public.business_dataset_reviews(business_id,created_at DESC);
ALTER TABLE public.business_dataset_reviews ENABLE ROW LEVEL SECURITY;
CREATE POLICY review_owner_read ON public.business_dataset_reviews
  FOR SELECT TO authenticated USING (
    EXISTS (SELECT 1 FROM public.businesses b WHERE b.id=business_id
      AND b.owner_id=(select auth.uid())));
REVOKE ALL ON public.business_dataset_reviews FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.business_dataset_reviews TO authenticated;

CREATE FUNCTION public.save_business_dataset_review(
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
        IF p_decimal_convention='dot' THEN
          IF v_cell !~ '^-?([0-9]+|[1-9][0-9]{0,2}(,[0-9]{3})+)(\.[0-9]{1,4})?$' THEN
            v_bad:=true;
          ELSE
            v_numeric:=replace(v_cell,',','');
          END IF;
        ELSE
          IF v_cell !~ '^-?([0-9]+|[1-9][0-9]{0,2}(\.[0-9]{3})+)(,[0-9]{1,4})?$' THEN
            v_bad:=true;
          ELSE
            v_numeric:=replace(replace(v_cell,'.',''),',','.');
          END IF;
        END IF;
        IF v_bad AND (v_numeric IS NULL OR
          (p_decimal_convention='dot' AND v_cell !~ '^-?([0-9]+|[1-9][0-9]{0,2}(,[0-9]{3})+)(\.[0-9]{1,4})?$') OR
          (p_decimal_convention='comma' AND v_cell !~ '^-?([0-9]+|[1-9][0-9]{0,2}(\.[0-9]{3})+)(,[0-9]{1,4})?$')) THEN
          v_row_issues:=v_row_issues||jsonb_build_array(jsonb_build_object(
            'column',v_col,'code','invalid_number',
            'message','Invalid or ambiguous number for selected format'));
          v_out:=v_out||jsonb_build_array(v_cell);
          v_numeric:=NULL;
          CONTINUE;
        END IF;
        IF length(v_numeric)>22 OR length(split_part(v_numeric,'.',1))>16 THEN
          v_bad:=true;
          v_row_issues:=v_row_issues||jsonb_build_array(jsonb_build_object(
            'column',v_col,'code','number_out_of_range',
            'message','Number exceeds supported precision'));
          v_out:=v_out||jsonb_build_array(v_cell);
        ELSE
          v_out:=v_out||jsonb_build_array(v_numeric);
        END IF;
        v_numeric:=NULL;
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

CREATE FUNCTION public.get_business_dataset_reviews(p_business_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $func$
DECLARE v_data jsonb;
BEGIN
  IF auth.uid() IS NULL OR p_business_id IS NULL
    OR NOT EXISTS (SELECT 1 FROM public.businesses b
      WHERE b.id=p_business_id AND b.owner_id=auth.uid()) THEN
    RAISE EXCEPTION 'Business access denied' USING ERRCODE='42501';
  END IF;
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id',r.id,'dataset_id',r.dataset_id,'file_name',d.file_name,
    'sheet_name',d.sheet_name,'dataset_kind',r.dataset_kind,
    'mapping_version',r.mapping_version,
    'accepted_rows',r.accepted_rows,'quarantined_rows',r.quarantined_rows,
    'duplicate_rows',r.duplicate_rows,'decimal_convention',r.decimal_convention,
    'column_roles',r.column_roles,'issues',r.issues,'created_at',r.created_at,
    'sample',coalesce((SELECT jsonb_agg(z.value ORDER BY z.ord)
      FROM jsonb_array_elements(r.normalized_rows)
      WITH ORDINALITY AS z(value,ord) WHERE z.ord<=3),'[]'::jsonb))
    ORDER BY r.created_at DESC),'[]'::jsonb) INTO v_data
  FROM (SELECT * FROM public.business_dataset_reviews
    WHERE business_id=p_business_id ORDER BY created_at DESC LIMIT 25) r
  JOIN public.business_uploaded_datasets d ON d.id=r.dataset_id
   AND d.business_id=r.business_id;
  RETURN jsonb_build_object('success',true,'read_only',true,
    'database_writes',0,'reviews',v_data,
    'note','These are reviewed datasets, not posted financial transactions.');
END;
$func$;

REVOKE ALL ON FUNCTION public.save_business_dataset_review(uuid,uuid,text,text,jsonb)
  FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.get_business_dataset_reviews(uuid)
  FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.save_business_dataset_review(uuid,uuid,text,text,jsonb)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_business_dataset_reviews(uuid)
  TO authenticated;
COMMIT;
