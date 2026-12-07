-- Feature 045 — Expense Import & Insights, sector-independent expense dataset.
-- Staging migration. Financial analytics never sum unlike currencies.
BEGIN;

CREATE TABLE IF NOT EXISTS public.business_expenses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id),
  external_id text NOT NULL CHECK (length(external_id) BETWEEN 1 AND 120),
  expense_date date NOT NULL,
  amount numeric(18,4) NOT NULL CHECK (amount > 0),
  currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
  category text NOT NULL CHECK (length(category) BETWEEN 1 AND 100),
  vendor text CHECK (vendor IS NULL OR length(vendor) <= 150),
  description text CHECK (description IS NULL OR length(description) <= 300),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(business_id,external_id)
);
CREATE INDEX IF NOT EXISTS idx_bp_expenses_business_date
  ON public.business_expenses(business_id,expense_date DESC);

CREATE TABLE IF NOT EXISTS public.business_expense_import_batches (
  id uuid PRIMARY KEY,
  business_id uuid NOT NULL REFERENCES public.businesses(id),
  file_name text NOT NULL CHECK (length(file_name) BETWEEN 1 AND 150),
  payload_hash text NOT NULL,
  submitted_count integer NOT NULL CHECK (submitted_count BETWEEN 1 AND 100),
  imported_count integer NOT NULL,
  skipped_count integer NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(business_id,id)
);

ALTER TABLE public.business_expenses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.business_expense_import_batches ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS bp_expenses_select_owner ON public.business_expenses;
CREATE POLICY bp_expenses_select_owner ON public.business_expenses
  FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.businesses b
    WHERE b.id=business_id AND b.owner_id=(select auth.uid())));
DROP POLICY IF EXISTS bp_expense_batches_select_owner ON public.business_expense_import_batches;
CREATE POLICY bp_expense_batches_select_owner ON public.business_expense_import_batches
  FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.businesses b
    WHERE b.id=business_id AND b.owner_id=(select auth.uid())));
REVOKE ALL ON public.business_expenses, public.business_expense_import_batches
  FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.business_expenses, public.business_expense_import_batches
  TO authenticated;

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

REVOKE ALL ON FUNCTION public.import_business_expenses(uuid,uuid,text,jsonb)
  FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.import_business_expenses(uuid,uuid,text,jsonb)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.get_business_expense_insights(p_business_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $function$
DECLARE
  v_result jsonb;
BEGIN
  IF p_business_id IS NULL OR auth.uid() IS NULL
     OR NOT EXISTS(SELECT 1 FROM public.businesses
        WHERE id=p_business_id AND owner_id=auth.uid()) THEN
    RAISE EXCEPTION 'Business access denied' USING ERRCODE='42501';
  END IF;
  SELECT jsonb_build_object(
    'success',true,'read_only',true,'database_writes',0,
    'expense_count',(SELECT count(*) FROM public.business_expenses WHERE business_id=p_business_id),
    'currency_totals',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'currency',x.currency,'total',x.total,'count',x.n) ORDER BY x.currency)
      FROM (SELECT currency,sum(amount) total,count(*) n
        FROM public.business_expenses WHERE business_id=p_business_id
        GROUP BY currency) x),'[]'::jsonb),
    'categories',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'currency',x.currency,'category',x.category,'total',x.total,'count',x.n)
      ORDER BY x.currency,x.total DESC,x.category)
      FROM (SELECT currency,category,sum(amount) total,count(*) n
        FROM public.business_expenses WHERE business_id=p_business_id
        GROUP BY currency,category) x),'[]'::jsonb),
    'months',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'currency',x.currency,'month',x.month_key,'total',x.total)
      ORDER BY x.month_key,x.currency)
      FROM (SELECT currency,to_char(expense_date,'YYYY-MM') AS month_key,
        sum(amount) total FROM public.business_expenses
        WHERE business_id=p_business_id
        GROUP BY currency,to_char(expense_date,'YYYY-MM')) x),'[]'::jsonb),
    'recent_imports',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'file_name',x.file_name,'created_at',x.created_at,
      'imported',x.imported_count,'skipped',x.skipped_count)
      ORDER BY x.created_at DESC)
      FROM (SELECT file_name,created_at,imported_count,skipped_count
        FROM public.business_expense_import_batches WHERE business_id=p_business_id
        ORDER BY created_at DESC LIMIT 5) x),'[]'::jsonb)
  ) INTO v_result;
  RETURN v_result;
END
$function$;
REVOKE ALL ON FUNCTION public.get_business_expense_insights(uuid)
  FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_business_expense_insights(uuid)
  TO authenticated;
COMMIT;

      OR v_amount_text !~ '^\\d{1,14}(\\.\\d{1,4})?$'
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

REVOKE ALL ON FUNCTION public.import_business_expenses(uuid,uuid,text,jsonb)
  FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.import_business_expenses(uuid,uuid,text,jsonb)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.get_business_expense_insights(p_business_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $function$
DECLARE
  v_result jsonb;
BEGIN
  IF p_business_id IS NULL OR auth.uid() IS NULL
     OR NOT EXISTS(SELECT 1 FROM public.businesses
        WHERE id=p_business_id AND owner_id=auth.uid()) THEN
    RAISE EXCEPTION 'Business access denied' USING ERRCODE='42501';
  END IF;
  SELECT jsonb_build_object(
    'success',true,'read_only',true,'database_writes',0,
    'expense_count',(SELECT count(*) FROM public.business_expenses WHERE business_id=p_business_id),
    'currency_totals',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'currency',x.currency,'total',x.total,'count',x.n) ORDER BY x.currency)
      FROM (SELECT currency,sum(amount) total,count(*) n
        FROM public.business_expenses WHERE business_id=p_business_id
        GROUP BY currency) x),'[]'::jsonb),
    'categories',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'currency',x.currency,'category',x.category,'total',x.total,'count',x.n)
      ORDER BY x.currency,x.total DESC,x.category)
      FROM (SELECT currency,category,sum(amount) total,count(*) n
        FROM public.business_expenses WHERE business_id=p_business_id
        GROUP BY currency,category) x),'[]'::jsonb),
    'months',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'currency',x.currency,'month',x.month_key,'total',x.total)
      ORDER BY x.month_key,x.currency)
      FROM (SELECT currency,to_char(expense_date,'YYYY-MM') AS month_key,
        sum(amount) total FROM public.business_expenses
        WHERE business_id=p_business_id
        GROUP BY currency,to_char(expense_date,'YYYY-MM')) x),'[]'::jsonb),
    'recent_imports',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'file_name',x.file_name,'created_at',x.created_at,
      'imported',x.imported_count,'skipped',x.skipped_count)
      ORDER BY x.created_at DESC)
      FROM (SELECT file_name,created_at,imported_count,skipped_count
        FROM public.business_expense_import_batches WHERE business_id=p_business_id
        ORDER BY created_at DESC LIMIT 5) x),'[]'::jsonb)
  ) INTO v_result;
  RETURN v_result;
END
$function$;
REVOKE ALL ON FUNCTION public.get_business_expense_insights(uuid)
  FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_business_expense_insights(uuid)
  TO authenticated;
COMMIT;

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

REVOKE ALL ON FUNCTION public.import_business_expenses(uuid,uuid,text,jsonb)
  FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.import_business_expenses(uuid,uuid,text,jsonb)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.get_business_expense_insights(p_business_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $function$
DECLARE
  v_result jsonb;
BEGIN
  IF p_business_id IS NULL OR auth.uid() IS NULL
     OR NOT EXISTS(SELECT 1 FROM public.businesses
        WHERE id=p_business_id AND owner_id=auth.uid()) THEN
    RAISE EXCEPTION 'Business access denied' USING ERRCODE='42501';
  END IF;
  SELECT jsonb_build_object(
    'success',true,'read_only',true,'database_writes',0,
    'expense_count',(SELECT count(*) FROM public.business_expenses WHERE business_id=p_business_id),
    'currency_totals',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'currency',x.currency,'total',x.total,'count',x.n) ORDER BY x.currency)
      FROM (SELECT currency,sum(amount) total,count(*) n
        FROM public.business_expenses WHERE business_id=p_business_id
        GROUP BY currency) x),'[]'::jsonb),
    'categories',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'currency',x.currency,'category',x.category,'total',x.total,'count',x.n)
      ORDER BY x.currency,x.total DESC,x.category)
      FROM (SELECT currency,category,sum(amount) total,count(*) n
        FROM public.business_expenses WHERE business_id=p_business_id
        GROUP BY currency,category) x),'[]'::jsonb),
    'months',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'currency',x.currency,'month',x.month_key,'total',x.total)
      ORDER BY x.month_key,x.currency)
      FROM (SELECT currency,to_char(expense_date,'YYYY-MM') AS month_key,
        sum(amount) total FROM public.business_expenses
        WHERE business_id=p_business_id
        GROUP BY currency,to_char(expense_date,'YYYY-MM')) x),'[]'::jsonb),
    'recent_imports',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'file_name',x.file_name,'created_at',x.created_at,
      'imported',x.imported_count,'skipped',x.skipped_count)
      ORDER BY x.created_at DESC)
      FROM (SELECT file_name,created_at,imported_count,skipped_count
        FROM public.business_expense_import_batches WHERE business_id=p_business_id
        ORDER BY created_at DESC LIMIT 5) x),'[]'::jsonb)
  ) INTO v_result;
  RETURN v_result;
END
$function$;
REVOKE ALL ON FUNCTION public.get_business_expense_insights(uuid)
  FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_business_expense_insights(uuid)
  TO authenticated;
COMMIT;

      OR v_amount_text !~ '^\\d{1,14}(\\.\\d{1,4})?$'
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

REVOKE ALL ON FUNCTION public.import_business_expenses(uuid,uuid,text,jsonb)
  FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.import_business_expenses(uuid,uuid,text,jsonb)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.get_business_expense_insights(p_business_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $function$
DECLARE
  v_result jsonb;
BEGIN
  IF p_business_id IS NULL OR auth.uid() IS NULL
     OR NOT EXISTS(SELECT 1 FROM public.businesses
        WHERE id=p_business_id AND owner_id=auth.uid()) THEN
    RAISE EXCEPTION 'Business access denied' USING ERRCODE='42501';
  END IF;
  SELECT jsonb_build_object(
    'success',true,'read_only',true,'database_writes',0,
    'expense_count',(SELECT count(*) FROM public.business_expenses WHERE business_id=p_business_id),
    'currency_totals',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'currency',x.currency,'total',x.total,'count',x.n) ORDER BY x.currency)
      FROM (SELECT currency,sum(amount) total,count(*) n
        FROM public.business_expenses WHERE business_id=p_business_id
        GROUP BY currency) x),'[]'::jsonb),
    'categories',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'currency',x.currency,'category',x.category,'total',x.total,'count',x.n)
      ORDER BY x.currency,x.total DESC,x.category)
      FROM (SELECT currency,category,sum(amount) total,count(*) n
        FROM public.business_expenses WHERE business_id=p_business_id
        GROUP BY currency,category) x),'[]'::jsonb),
    'months',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'currency',x.currency,'month',x.month_key,'total',x.total)
      ORDER BY x.month_key,x.currency)
      FROM (SELECT currency,to_char(expense_date,'YYYY-MM') AS month_key,
        sum(amount) total FROM public.business_expenses
        WHERE business_id=p_business_id
        GROUP BY currency,to_char(expense_date,'YYYY-MM')) x),'[]'::jsonb),
    'recent_imports',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'file_name',x.file_name,'created_at',x.created_at,
      'imported',x.imported_count,'skipped',x.skipped_count)
      ORDER BY x.created_at DESC)
      FROM (SELECT file_name,created_at,imported_count,skipped_count
        FROM public.business_expense_import_batches WHERE business_id=p_business_id
        ORDER BY created_at DESC LIMIT 5) x),'[]'::jsonb)
  ) INTO v_result;
  RETURN v_result;
END
$function$;
REVOKE ALL ON FUNCTION public.get_business_expense_insights(uuid)
  FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.get_business_expense_insights(uuid)
  TO authenticated;
COMMIT;
