-- Read-only preflight for standard expense import; source-isolated and
-- conservative when multiple expense records appear indistinguishable.
BEGIN;
CREATE OR REPLACE FUNCTION public.preview_business_expense_import(
 p_business_id uuid,p_rows jsonb
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE
 v_item jsonb;v_id text;v_date_text text;v_date date;v_amount numeric;
 v_currency text;v_category text;v_vendor text;v_description text;
 v_index integer:=0;v_seen_ids text[]:=ARRAY[]::text[];
 v_signatures text[]:=ARRAY[]::text[];v_signature text;
 v_conflicts jsonb:='[]'::jsonb;v_possible jsonb:='[]'::jsonb;
 v_already int:=0;v_new int:=0;v_existing public.business_expenses%ROWTYPE;
 v_candidates integer;
BEGIN
 IF auth.uid() IS NULL OR p_business_id IS NULL
 OR NOT EXISTS(SELECT 1 FROM public.businesses b
   WHERE b.id=p_business_id AND b.owner_id=auth.uid()) THEN
   RAISE EXCEPTION 'Business access denied' USING ERRCODE='42501';
 END IF;
 IF jsonb_typeof(p_rows) IS DISTINCT FROM 'array'
 OR jsonb_array_length(p_rows) NOT BETWEEN 1 AND 100 THEN
   RAISE EXCEPTION 'Invalid expense preflight' USING ERRCODE='22023';
 END IF;
 FOR v_item IN SELECT value FROM jsonb_array_elements(p_rows) LOOP
   v_index:=v_index+1;
   IF jsonb_typeof(v_item) IS DISTINCT FROM 'object' THEN
     RAISE EXCEPTION 'Invalid expense row' USING ERRCODE='22023';
   END IF;
   v_id:=btrim(coalesce(v_item->>'external_id',''));
   v_date_text:=coalesce(v_item->>'date','');
   v_currency:=upper(btrim(coalesce(v_item->>'currency','')));
   v_category:=btrim(coalesce(v_item->>'category',''));
   v_vendor:=nullif(btrim(coalesce(v_item->>'vendor','')),'');
   v_description:=nullif(btrim(coalesce(v_item->>'description','')),'');
   IF length(v_id) NOT BETWEEN 1 AND 120
     OR v_id=ANY(v_seen_ids)
     OR v_date_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
     OR coalesce(v_item->>'amount','') !~ '^[0-9]{1,14}([.][0-9]{1,4})?$'
     OR v_currency !~ '^[A-Z]{3}$'
     OR length(v_category) NOT BETWEEN 1 AND 100
     OR length(coalesce(v_vendor,''))>150
     OR length(coalesce(v_description,''))>300 THEN
      RAISE EXCEPTION 'Invalid or repeated expense row' USING ERRCODE='22023';
   END IF;
   v_seen_ids:=array_append(v_seen_ids,v_id);
   BEGIN
     v_date:=v_date_text::date;
     v_amount:=(v_item->>'amount')::numeric;
   EXCEPTION WHEN OTHERS THEN
     RAISE EXCEPTION 'Invalid expense date or amount' USING ERRCODE='22023';
   END;
   IF to_char(v_date,'YYYY-MM-DD')<>v_date_text
     OR v_date<date '2000-01-01' OR v_date>current_date+1
     OR v_amount<=0 OR v_amount>1000000000000 THEN
     RAISE EXCEPTION 'Expense outside supported range' USING ERRCODE='22023';
   END IF;
   v_signature:=md5(jsonb_build_array(v_date,v_currency,
     lower(coalesce(v_vendor,'')),v_amount)::text);
   IF v_signature=ANY(v_signatures) THEN
      v_possible:=v_possible||jsonb_build_array(jsonb_build_object(
       'row',v_index+1,'code','possible_within_file_overlap'));
   END IF;
   v_signatures:=array_append(v_signatures,v_signature);
   SELECT * INTO v_existing FROM public.business_expenses e
     WHERE e.business_id=p_business_id AND e.external_id=v_id;
   IF FOUND THEN
     IF v_existing.expense_date<>v_date OR v_existing.amount<>v_amount
       OR v_existing.currency<>v_currency
       OR v_existing.category<>v_category
       OR v_existing.vendor IS DISTINCT FROM v_vendor
       OR v_existing.description IS DISTINCT FROM v_description THEN
       v_conflicts:=v_conflicts||jsonb_build_array(jsonb_build_object(
         'row',v_index+1,'code','existing_id_conflict'));
     ELSE
       v_already:=v_already+1;
     END IF;
   ELSE
     v_new:=v_new+1;
     SELECT count(*) INTO v_candidates FROM public.business_expenses e
       LEFT JOIN public.business_expense_tax_details t ON t.expense_id=e.id
       WHERE e.business_id=p_business_id AND e.expense_date=v_date
         AND e.currency=v_currency
         AND lower(coalesce(btrim(e.vendor),''))=
             lower(coalesce(v_vendor,''))
         AND (e.amount=v_amount OR t.net_amount=v_amount
             OR t.gross_amount=v_amount);
     IF v_candidates>0 THEN
       v_possible:=v_possible||jsonb_build_array(jsonb_build_object(
         'row',v_index+1,'code','possible_cross_file_overlap',
         'matching_records',v_candidates));
     END IF;
   END IF;
 END LOOP;
 RETURN jsonb_build_object('success',true,'read_only',true,
  'database_writes',0,'submitted',v_index,'new_rows',v_new,
  'already_posted',v_already,'id_conflicts',v_conflicts,
  'possible_overlaps',v_possible,
  'requires_manual_review',jsonb_array_length(v_conflicts)>0
    OR jsonb_array_length(v_possible)>0,
  'partial_data',true,
  'scope','Posted BusinessPilot expenses only; other providers are not reconciled.');
END
$fn$;
REVOKE ALL ON FUNCTION public.preview_business_expense_import(uuid,jsonb)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.preview_business_expense_import(uuid,jsonb)
 TO authenticated;
COMMIT;
