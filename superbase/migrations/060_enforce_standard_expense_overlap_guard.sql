-- Standard CSV expense import: enforce preflight under tenant lock.
-- Never accepts a client-only duplicate check as sufficient.
BEGIN;
CREATE OR REPLACE FUNCTION public.import_business_expenses(
  p_business_id uuid,
  p_batch_id uuid,
  p_file_name text,
  p_rows jsonb
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE
  v_owner uuid;
  v_count integer;
  v_item jsonb;
  v_id text;
  v_date date;
  v_amount numeric(18,4);
  v_currency text;
  v_category text;
  v_vendor text;
  v_description text;
  v_existing public.business_expenses%ROWTYPE;
  v_imported integer := 0;
  v_skipped integer := 0;
  v_hash text;
  v_previous public.business_expense_import_batches%ROWTYPE;
  v_ids text[] := '{}'::text[];
  v_date_text text;
  v_amount_text text;
  v_preflight jsonb;
BEGIN
  IF p_business_id IS NULL OR p_batch_id IS NULL
    OR p_file_name IS NULL OR length(btrim(p_file_name)) NOT BETWEEN 1 AND 150
    OR jsonb_typeof(p_rows) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Invalid import request' USING ERRCODE='22023';
  END IF;
  v_count := jsonb_array_length(p_rows);
  IF v_count < 1 OR v_count > 100 THEN
    RAISE EXCEPTION 'Import batch must contain between 1 and 100 rows'
      USING ERRCODE='22023';
  END IF;

  -- Serialize imports per business; prevent check-then-insert races.
  SELECT b.owner_id INTO v_owner
    FROM public.businesses b WHERE b.id=p_business_id
    FOR UPDATE OF b;
  IF v_owner IS NULL OR auth.uid() IS NULL OR v_owner<>auth.uid() THEN
    RAISE EXCEPTION 'Business access denied' USING ERRCODE='42501';
  END IF;

  v_hash := md5(p_rows::text);
  SELECT * INTO v_previous FROM public.business_expense_import_batches
    WHERE id=p_batch_id AND business_id=p_business_id;
  IF FOUND THEN
    IF v_previous.payload_hash<>v_hash OR v_previous.file_name<>btrim(p_file_name) THEN
      RAISE EXCEPTION 'Batch ID reused with different content' USING ERRCODE='22023';
    END IF;
    RETURN jsonb_build_object('success',true,'replayed',true,
      'imported',v_previous.imported_count,'skipped',v_previous.skipped_count,
      'submitted',v_previous.submitted_count,'batch_id',p_batch_id);
  END IF;

  v_preflight:=public.preview_business_expense_import(
    p_business_id,p_rows);
  IF coalesce((v_preflight->>'requires_manual_review')::boolean,true) THEN
    RAISE EXCEPTION 'Possible overlapping expense requires reconciliation'
      USING ERRCODE='23505';
  END IF;

  -- Whole batch is transactional: any invalid or conflicting row aborts all.
  FOR v_item IN SELECT value FROM jsonb_array_elements(p_rows) LOOP
    IF jsonb_typeof(v_item)<>'object' THEN
      RAISE EXCEPTION 'Expense row must be an object' USING ERRCODE='22023';
    END IF;
    v_id := btrim(coalesce(v_item->>'external_id',''));
    v_date_text := coalesce(v_item->>'date','');
    v_amount_text := coalesce(v_item->>'amount','');
    v_currency := upper(btrim(coalesce(v_item->>'currency','')));
    v_category := btrim(coalesce(v_item->>'category',''));
    v_vendor := nullif(btrim(coalesce(v_item->>'vendor','')),'');
    v_description := nullif(btrim(coalesce(v_item->>'description','')),'');
    IF length(v_id) NOT BETWEEN 1 AND 120
      OR v_id=ANY(v_ids)
      OR v_date_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
      OR v_amount_text !~ '^[0-9]{1,14}([.][0-9]{1,4})?$'
      OR v_currency !~ '^[A-Z]{3}$'
      OR length(v_category) NOT BETWEEN 1 AND 100
      OR length(coalesce(v_vendor,''))>150
      OR length(coalesce(v_description,''))>300 THEN
      RAISE EXCEPTION 'Invalid, duplicated, or unsupported expense row'
        USING ERRCODE='22023';
    END IF;
    v_ids := array_append(v_ids,v_id);
    BEGIN
      v_date := v_date_text::date;
      v_amount := v_amount_text::numeric(18,4);
    EXCEPTION WHEN others THEN
      RAISE EXCEPTION 'Invalid expense date or amount' USING ERRCODE='22023';
    END;
    IF to_char(v_date,'YYYY-MM-DD')<>v_date_text
       OR v_date > current_date + 1 OR v_date < date '2000-01-01'
       OR v_amount<=0 THEN
       RAISE EXCEPTION 'Expense date or amount outside supported range'
         USING ERRCODE='22023';
    END IF;

    SELECT * INTO v_existing FROM public.business_expenses
    WHERE business_id=p_business_id AND external_id=v_id;
    IF FOUND THEN
      IF v_existing.expense_date<>v_date OR v_existing.amount<>v_amount
         OR v_existing.currency<>v_currency OR v_existing.category<>v_category
         OR v_existing.vendor IS DISTINCT FROM v_vendor
         OR v_existing.description IS DISTINCT FROM v_description THEN
         RAISE EXCEPTION 'Existing expense ID has conflicting data: %',v_id
           USING ERRCODE='23505';
      END IF;
      v_skipped := v_skipped+1;
    ELSE
      INSERT INTO public.business_expenses(
        business_id,external_id,expense_date,amount,currency,category,vendor,description)
      VALUES(p_business_id,v_id,v_date,v_amount,v_currency,v_category,v_vendor,v_description);
      v_imported := v_imported+1;
    END IF;
  END LOOP;

  INSERT INTO public.business_expense_import_batches(
    id,business_id,file_name,payload_hash,submitted_count,imported_count,skipped_count)
  VALUES(p_batch_id,p_business_id,btrim(p_file_name),v_hash,v_count,v_imported,v_skipped);

  RETURN jsonb_build_object('success',true,'replayed',false,
    'submitted',v_count,'imported',v_imported,'skipped',v_skipped,
    'batch_id',p_batch_id);
END
$function$;


COMMIT;
