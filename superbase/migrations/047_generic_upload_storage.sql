-- BusinessPilot 047: owner-scoped safe storage for arbitrary CSV/XLSX tables.
-- These rows are NOT canonical sales, payments, invoices, or expenses.
BEGIN;

CREATE TABLE public.business_uploaded_datasets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id),
  uploaded_by uuid NOT NULL REFERENCES auth.users(id),
  file_name text NOT NULL CHECK (length(file_name) BETWEEN 1 AND 150),
  sheet_name text NOT NULL CHECK (length(sheet_name) BETWEEN 1 AND 80),
  column_names jsonb NOT NULL,
  data_rows jsonb NOT NULL,
  column_profile jsonb NOT NULL,
  row_count integer NOT NULL CHECK (row_count BETWEEN 1 AND 100),
  payload_hash text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (business_id,payload_hash)
);

CREATE TABLE public.business_upload_audit (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  business_id uuid NOT NULL REFERENCES public.businesses(id),
  dataset_id uuid NOT NULL,
  actor_user_id uuid NOT NULL REFERENCES auth.users(id),
  action text NOT NULL CHECK(action IN ('uploaded','deleted')),
  file_name text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX idx_uploaded_datasets_business ON public.business_uploaded_datasets
  (business_id,created_at DESC);
CREATE INDEX idx_upload_audit_business ON public.business_upload_audit
  (business_id,created_at DESC);

ALTER TABLE public.business_uploaded_datasets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.business_upload_audit ENABLE ROW LEVEL SECURITY;

CREATE POLICY upload_owner_read ON public.business_uploaded_datasets
 FOR SELECT TO authenticated
 USING(EXISTS (SELECT 1 FROM public.businesses b
   WHERE b.id=business_id AND b.owner_id=(select auth.uid())));
CREATE POLICY upload_audit_owner_read ON public.business_upload_audit
 FOR SELECT TO authenticated
 USING(EXISTS (SELECT 1 FROM public.businesses b
   WHERE b.id=business_id AND b.owner_id=(select auth.uid())));

REVOKE ALL ON public.business_uploaded_datasets,public.business_upload_audit
 FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.business_uploaded_datasets,public.business_upload_audit
 TO authenticated;

CREATE OR REPLACE FUNCTION public.save_business_uploaded_dataset(
  p_business_id uuid,
  p_file_name text,
  p_sheet_name text,
  p_columns jsonb,
  p_rows jsonb
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $func$
DECLARE
  v_owner uuid;
  v_cols integer;
  v_rows integer;
  v_row jsonb;
  v_value jsonb;
  v_name text;
  v_names text[]:='{}';
  v_filled integer[];
  v_c integer;
  v_i integer;
  v_j integer;
  v_profile jsonb:='[]'::jsonb;
  v_hash text;
  v_previous public.business_uploaded_datasets%ROWTYPE;
  v_saved uuid;
BEGIN
  IF p_business_id IS NULL OR p_file_name IS NULL
    OR length(btrim(p_file_name)) NOT BETWEEN 1 AND 150
    OR p_sheet_name IS NULL OR length(btrim(p_sheet_name)) NOT BETWEEN 1 AND 80
    OR jsonb_typeof(p_columns) IS DISTINCT FROM 'array'
    OR jsonb_typeof(p_rows) IS DISTINCT FROM 'array'
    OR length(p_rows::text)>500000 THEN
    RAISE EXCEPTION 'Invalid upload' USING ERRCODE='22023';
  END IF;
  v_cols:=jsonb_array_length(p_columns);
  v_rows:=jsonb_array_length(p_rows);
  IF v_cols NOT BETWEEN 3 AND 40 OR v_rows NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Unsupported file shape' USING ERRCODE='22023';
  END IF;
  v_filled:=array_fill(0,ARRAY[v_cols]);

  FOR v_i IN 0..v_cols-1 LOOP
    v_value:=p_columns->v_i;
    IF jsonb_typeof(v_value)<>'string' THEN
      RAISE EXCEPTION 'Invalid column name' USING ERRCODE='22023';
    END IF;
    v_name:=btrim(v_value#>>'{}');
    IF length(v_name) NOT BETWEEN 1 AND 80 OR lower(v_name)=ANY(v_names) THEN
      RAISE EXCEPTION 'Repeated or invalid column name' USING ERRCODE='22023';
    END IF;
    v_names:=array_append(v_names,lower(v_name));
  END LOOP;

  FOR v_i IN 0..v_rows-1 LOOP
    v_row:=p_rows->v_i;
    IF jsonb_typeof(v_row)<>'array' OR jsonb_array_length(v_row)<>v_cols THEN
      RAISE EXCEPTION 'A row does not match its columns' USING ERRCODE='22023';
    END IF;
    FOR v_j IN 0..v_cols-1 LOOP
      v_value:=v_row->v_j;
      IF jsonb_typeof(v_value) NOT IN ('string','null') THEN
        RAISE EXCEPTION 'Unsupported cell type' USING ERRCODE='22023';
      END IF;
      v_name:=coalesce(v_value#>>'{}','');
      IF length(v_name)>1000 OR left(ltrim(v_name),1)='=' THEN
        RAISE EXCEPTION 'Unsafe or oversized cell' USING ERRCODE='22023';
      END IF;
      IF btrim(v_name)<>'' THEN
        v_filled[v_j+1]:=v_filled[v_j+1]+1;
      END IF;
    END LOOP;
  END LOOP;

  SELECT owner_id INTO v_owner FROM public.businesses
    WHERE id=p_business_id FOR UPDATE;
  IF auth.uid() IS NULL OR v_owner IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'Business access denied' USING ERRCODE='42501';
  END IF;

  FOR v_i IN 0..v_cols-1 LOOP
    v_profile:=v_profile||jsonb_build_array(jsonb_build_object(
       'column',p_columns->>v_i,
       'filled_rows',v_filled[v_i+1],
       'missing_rows',v_rows-v_filled[v_i+1]
    ));
  END LOOP;

  v_hash:=md5(jsonb_build_object('columns',p_columns,'rows',p_rows)::text);
  SELECT * INTO v_previous FROM public.business_uploaded_datasets
    WHERE business_id=p_business_id AND payload_hash=v_hash;
  IF FOUND THEN
    IF v_previous.column_names<>p_columns OR v_previous.data_rows<>p_rows THEN
      RAISE EXCEPTION 'Upload fingerprint conflict' USING ERRCODE='23505';
    END IF;
    RETURN jsonb_build_object('success',true,'already_saved',true,
      'dataset_id',v_previous.id,'row_count',v_previous.row_count);
  END IF;

  INSERT INTO public.business_uploaded_datasets(
    business_id,uploaded_by,file_name,sheet_name,
    column_names,data_rows,column_profile,row_count,payload_hash)
  VALUES(p_business_id,auth.uid(),btrim(p_file_name),btrim(p_sheet_name),
    p_columns,p_rows,v_profile,v_rows,v_hash)
  RETURNING id INTO v_saved;

  INSERT INTO public.business_upload_audit(
    business_id,dataset_id,actor_user_id,action,file_name)
  VALUES(p_business_id,v_saved,auth.uid(),'uploaded',btrim(p_file_name));

  RETURN jsonb_build_object('success',true,'already_saved',false,
    'dataset_id',v_saved,'row_count',v_rows);
END;
$func$;

CREATE OR REPLACE FUNCTION public.get_business_uploaded_datasets(
  p_business_id uuid
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $func$
DECLARE
 v_items jsonb;
BEGIN
 IF p_business_id IS NULL OR auth.uid() IS NULL OR
    NOT EXISTS(SELECT 1 FROM public.businesses b WHERE
      b.id=p_business_id AND b.owner_id=auth.uid()) THEN
    RAISE EXCEPTION 'Business access denied' USING ERRCODE='42501';
 END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object(
   'id',d.id,'file_name',d.file_name,'sheet_name',d.sheet_name,
   'row_count',d.row_count,'column_names',d.column_names,
   'column_profile',d.column_profile,'created_at',d.created_at,
   'sample',coalesce((
      SELECT jsonb_agg(x.value ORDER BY x.ord)
      FROM jsonb_array_elements(d.data_rows) WITH ORDINALITY AS x(value,ord)
      WHERE x.ord<=3
     ),'[]'::jsonb)
 ) ORDER BY d.created_at DESC,d.id DESC),'[]'::jsonb)
 INTO v_items
 FROM (SELECT * FROM public.business_uploaded_datasets
    WHERE business_id=p_business_id ORDER BY created_at DESC,id DESC LIMIT 25) d;

 RETURN jsonb_build_object('success',true,'read_only',true,
  'database_writes',0,'datasets',v_items);
END;
$func$;

CREATE OR REPLACE FUNCTION public.delete_business_uploaded_dataset(
  p_business_id uuid,p_dataset_id uuid
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $func$
DECLARE
 v_owner uuid;
 v_filename text;
BEGIN
 IF p_business_id IS NULL OR p_dataset_id IS NULL THEN
   RAISE EXCEPTION 'Invalid delete request' USING ERRCODE='22023';
 END IF;
 SELECT owner_id INTO v_owner FROM public.businesses
  WHERE id=p_business_id FOR UPDATE;
 IF auth.uid() IS NULL OR v_owner IS DISTINCT FROM auth.uid() THEN
   RAISE EXCEPTION 'Business access denied' USING ERRCODE='42501';
 END IF;
 DELETE FROM public.business_uploaded_datasets
   WHERE id=p_dataset_id AND business_id=p_business_id
   RETURNING file_name INTO v_filename;
 IF v_filename IS NULL THEN
   RAISE EXCEPTION 'Dataset not found' USING ERRCODE='22023';
 END IF;
 INSERT INTO public.business_upload_audit(
   business_id,dataset_id,actor_user_id,action,file_name)
 VALUES(p_business_id,p_dataset_id,auth.uid(),'deleted',v_filename);
 RETURN jsonb_build_object('success',true,'deleted',true);
END;
$func$;

REVOKE ALL ON FUNCTION public.save_business_uploaded_dataset(uuid,text,text,jsonb,jsonb)
 FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.get_business_uploaded_datasets(uuid)
 FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.delete_business_uploaded_dataset(uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.save_business_uploaded_dataset(uuid,text,text,jsonb,jsonb)
 TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_business_uploaded_datasets(uuid)
 TO authenticated;
GRANT EXECUTE ON FUNCTION public.delete_business_uploaded_dataset(uuid,uuid)
 TO authenticated;
COMMIT;