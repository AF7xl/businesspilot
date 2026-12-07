-- Block suspicious date inversions in the server preflight, including
-- imports invoked directly through RPC. Never touch existing expense rows.
BEGIN;
CREATE OR REPLACE FUNCTION public.preview_business_vat_expense_import(
 p_business_id uuid,p_rows jsonb,p_basis text
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE
 v_item jsonb;v_date date;v_date_text text;v_external text;v_currency text;
 v_net numeric;v_tax numeric;v_gross numeric;v_selected numeric;
 v_exp public.business_expenses%ROWTYPE;v_taxrow public.business_expense_tax_details%ROWTYPE;
 v_conflicts jsonb:='[]'::jsonb;v_possible jsonb:='[]'::jsonb;
 v_existing integer:=0;v_new integer:=0;v_i integer:=0;v_hit integer;
 v_seen text[]:=ARRAY[]::text[];
 v_fingerprints text[]:=ARRAY[]::text[];v_fingerprint text;
 v_first_row integer;
BEGIN
 IF auth.uid() IS NULL OR p_business_id IS NULL OR NOT EXISTS(
   SELECT 1 FROM public.businesses b
    WHERE b.id=p_business_id AND b.owner_id=auth.uid()
 ) THEN
   RAISE EXCEPTION 'Business access denied' USING ERRCODE='42501';
 END IF;
 IF p_basis IS NULL OR p_basis NOT IN ('gross','net')
   OR jsonb_typeof(p_rows) IS DISTINCT FROM 'array'
   OR jsonb_array_length(p_rows) NOT BETWEEN 1 AND 100 THEN
   RAISE EXCEPTION 'Invalid VAT preflight request' USING ERRCODE='22023';
 END IF;
 -- Fail closed on likely locale-inverted dates. Example: DD/MM October
 -- worksheet decoded as YYYY-02-10, YYYY-03-10, ... YYYY-11-10.
 -- This is an anomaly detection, never permission to swap dates.
 IF EXISTS(
  SELECT 1 FROM (
    SELECT right(x.value->>'date',2) AS day_of_month,
      count(*) AS n,
      count(DISTINCT left(x.value->>'date',7)) AS months
    FROM jsonb_array_elements(p_rows) AS x(value)
    WHERE x.value->>'date' ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}
   v_i:=v_i+1;
   IF jsonb_typeof(v_item) IS DISTINCT FROM 'object' THEN
     RAISE EXCEPTION 'Invalid VAT row' USING ERRCODE='22023';
   END IF;
   v_external:=btrim(coalesce(v_item->>'external_id',''));
   v_date_text:=coalesce(v_item->>'date','');
   v_currency:=coalesce(v_item->>'currency','');
   IF length(v_external) NOT BETWEEN 1 AND 120 OR v_external=ANY(v_seen)
      OR v_date_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
      OR v_currency !~ '^[A-Z]{3}$'
      OR coalesce(v_item->>'net_amount','') !~ '^[0-9]{1,14}([.][0-9]{1,4})?$'
      OR coalesce(v_item->>'vat_amount','') !~ '^[0-9]{1,14}([.][0-9]{1,4})?$'
      OR coalesce(v_item->>'gross_amount','') !~ '^[0-9]{1,14}([.][0-9]{1,4})?$'
      OR coalesce(v_item->>'amount','') !~ '^[0-9]{1,14}([.][0-9]{1,4})?$'
   THEN
      RAISE EXCEPTION 'Invalid or duplicate VAT source row' USING ERRCODE='22023';
   END IF;
   v_seen:=array_append(v_seen,v_external);
   BEGIN
     v_date:=v_date_text::date;
   EXCEPTION WHEN OTHERS THEN
     RAISE EXCEPTION 'Invalid VAT date' USING ERRCODE='22023';
   END;
   IF to_char(v_date,'YYYY-MM-DD')<>v_date_text THEN
     RAISE EXCEPTION 'Invalid VAT date' USING ERRCODE='22023';
   END IF;
   v_net:=(v_item->>'net_amount')::numeric;
   v_tax:=(v_item->>'vat_amount')::numeric;
   v_gross:=(v_item->>'gross_amount')::numeric;
   v_selected:=CASE WHEN p_basis='gross' THEN v_gross ELSE v_net END;
   IF v_net<=0 OR v_tax<0 OR v_gross<=0
     OR abs(v_net+v_tax-v_gross)>0.02
     OR (v_item->>'amount')::numeric<>v_selected THEN
      RAISE EXCEPTION 'VAT amounts do not reconcile' USING ERRCODE='22023';
   END IF;
   v_fingerprint:=md5(jsonb_build_array(
     v_date,v_currency,lower(coalesce(btrim(v_item->>'vendor'),'')),
     v_selected,v_net,v_tax,v_gross)::text);
   v_first_row:=array_position(v_fingerprints,v_fingerprint);
   IF v_first_row IS NOT NULL THEN
     v_possible:=v_possible||jsonb_build_array(jsonb_build_object(
       'row',v_i+1,'code','possible_within_file_overlap',
       'matching_source_row',v_first_row+1,
       'matching_records',1));
   END IF;
   v_fingerprints:=array_append(v_fingerprints,v_fingerprint);
   SELECT * INTO v_exp FROM public.business_expenses e
     WHERE e.business_id=p_business_id AND e.external_id=v_external;
   IF FOUND THEN
     SELECT * INTO v_taxrow FROM public.business_expense_tax_details t
        WHERE t.business_id=p_business_id AND t.expense_id=v_exp.id;
     IF v_exp.expense_date<>v_date OR v_exp.currency<>v_currency
        OR v_exp.category IS DISTINCT FROM nullif(btrim(v_item->>'category'),'')
        OR v_exp.vendor IS DISTINCT FROM nullif(btrim(v_item->>'vendor'),'')
        OR v_exp.amount<>v_selected
        OR v_exp.description IS DISTINCT FROM nullif(btrim(v_item->>'description'),'')
        OR NOT FOUND
        OR v_taxrow.net_amount<>v_net OR v_taxrow.vat_amount<>v_tax
        OR v_taxrow.gross_amount<>v_gross OR v_taxrow.amount_basis<>p_basis THEN
        v_conflicts:=v_conflicts||jsonb_build_array(jsonb_build_object(
          'row',v_i+1,'code','existing_id_conflict'));
     ELSE
        v_existing:=v_existing+1;
     END IF;
   ELSE
     v_new:=v_new+1;
     -- Same date, currency, vendor, and equal net/gross or selected
     -- total may represent a different-source copy. Never auto-match it.
     SELECT count(*) INTO v_hit FROM public.business_expenses e
       LEFT JOIN public.business_expense_tax_details t ON t.expense_id=e.id
       WHERE e.business_id=p_business_id AND e.expense_date=v_date
         AND e.currency=v_currency
         AND coalesce(lower(btrim(e.vendor)),'')=
             coalesce(lower(btrim(v_item->>'vendor')),'')
         AND (e.amount=v_selected OR t.net_amount=v_net
           OR t.gross_amount=v_gross);
     IF v_hit>0 THEN
       v_possible:=v_possible||jsonb_build_array(jsonb_build_object(
         'row',v_i+1,'code','possible_cross_file_overlap',
         'matching_records',v_hit));
     END IF;
   END IF;
 END LOOP;
 RETURN jsonb_build_object('success',true,'read_only',true,
   'database_writes',0,'submitted',v_i,'new_rows',v_new,
   'already_posted',v_existing,
   'id_conflicts',v_conflicts,'possible_overlaps',v_possible,
   'requires_manual_review',jsonb_array_length(v_conflicts)>0
      OR jsonb_array_length(v_possible)>0,
   'scope','Existing BusinessPilot expense records only; POS, bank and external accounting sources are not reconciled.',
   'partial_data',true);
END
$fn$;
    GROUP BY right(x.value->>'date',2)
  ) anomaly
  WHERE anomaly.n>=8 AND anomaly.months>=4
    AND anomaly.n*10>=jsonb_array_length(p_rows)*4
 ) THEN
   RAISE EXCEPTION 'Possible day/month reversal in VAT source dates. '
     'Verify the original Excel month and day before financial posting'
     USING ERRCODE='22023';
 END IF;
 FOR v_item IN SELECT value FROM jsonb_array_elements(p_rows) LOOP
   v_i:=v_i+1;
   IF jsonb_typeof(v_item) IS DISTINCT FROM 'object' THEN
     RAISE EXCEPTION 'Invalid VAT row' USING ERRCODE='22023';
   END IF;
   v_external:=btrim(coalesce(v_item->>'external_id',''));
   v_date_text:=coalesce(v_item->>'date','');
   v_currency:=coalesce(v_item->>'currency','');
   IF length(v_external) NOT BETWEEN 1 AND 120 OR v_external=ANY(v_seen)
      OR v_date_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
      OR v_currency !~ '^[A-Z]{3}$'
      OR coalesce(v_item->>'net_amount','') !~ '^[0-9]{1,14}([.][0-9]{1,4})?$'
      OR coalesce(v_item->>'vat_amount','') !~ '^[0-9]{1,14}([.][0-9]{1,4})?$'
      OR coalesce(v_item->>'gross_amount','') !~ '^[0-9]{1,14}([.][0-9]{1,4})?$'
      OR coalesce(v_item->>'amount','') !~ '^[0-9]{1,14}([.][0-9]{1,4})?$'
   THEN
      RAISE EXCEPTION 'Invalid or duplicate VAT source row' USING ERRCODE='22023';
   END IF;
   v_seen:=array_append(v_seen,v_external);
   BEGIN
     v_date:=v_date_text::date;
   EXCEPTION WHEN OTHERS THEN
     RAISE EXCEPTION 'Invalid VAT date' USING ERRCODE='22023';
   END;
   IF to_char(v_date,'YYYY-MM-DD')<>v_date_text THEN
     RAISE EXCEPTION 'Invalid VAT date' USING ERRCODE='22023';
   END IF;
   v_net:=(v_item->>'net_amount')::numeric;
   v_tax:=(v_item->>'vat_amount')::numeric;
   v_gross:=(v_item->>'gross_amount')::numeric;
   v_selected:=CASE WHEN p_basis='gross' THEN v_gross ELSE v_net END;
   IF v_net<=0 OR v_tax<0 OR v_gross<=0
     OR abs(v_net+v_tax-v_gross)>0.02
     OR (v_item->>'amount')::numeric<>v_selected THEN
      RAISE EXCEPTION 'VAT amounts do not reconcile' USING ERRCODE='22023';
   END IF;
   v_fingerprint:=md5(jsonb_build_array(
     v_date,v_currency,lower(coalesce(btrim(v_item->>'vendor'),'')),
     v_selected,v_net,v_tax,v_gross)::text);
   v_first_row:=array_position(v_fingerprints,v_fingerprint);
   IF v_first_row IS NOT NULL THEN
     v_possible:=v_possible||jsonb_build_array(jsonb_build_object(
       'row',v_i+1,'code','possible_within_file_overlap',
       'matching_source_row',v_first_row+1,
       'matching_records',1));
   END IF;
   v_fingerprints:=array_append(v_fingerprints,v_fingerprint);
   SELECT * INTO v_exp FROM public.business_expenses e
     WHERE e.business_id=p_business_id AND e.external_id=v_external;
   IF FOUND THEN
     SELECT * INTO v_taxrow FROM public.business_expense_tax_details t
        WHERE t.business_id=p_business_id AND t.expense_id=v_exp.id;
     IF v_exp.expense_date<>v_date OR v_exp.currency<>v_currency
        OR v_exp.category IS DISTINCT FROM nullif(btrim(v_item->>'category'),'')
        OR v_exp.vendor IS DISTINCT FROM nullif(btrim(v_item->>'vendor'),'')
        OR v_exp.amount<>v_selected
        OR v_exp.description IS DISTINCT FROM nullif(btrim(v_item->>'description'),'')
        OR NOT FOUND
        OR v_taxrow.net_amount<>v_net OR v_taxrow.vat_amount<>v_tax
        OR v_taxrow.gross_amount<>v_gross OR v_taxrow.amount_basis<>p_basis THEN
        v_conflicts:=v_conflicts||jsonb_build_array(jsonb_build_object(
          'row',v_i+1,'code','existing_id_conflict'));
     ELSE
        v_existing:=v_existing+1;
     END IF;
   ELSE
     v_new:=v_new+1;
     -- Same date, currency, vendor, and equal net/gross or selected
     -- total may represent a different-source copy. Never auto-match it.
     SELECT count(*) INTO v_hit FROM public.business_expenses e
       LEFT JOIN public.business_expense_tax_details t ON t.expense_id=e.id
       WHERE e.business_id=p_business_id AND e.expense_date=v_date
         AND e.currency=v_currency
         AND coalesce(lower(btrim(e.vendor)),'')=
             coalesce(lower(btrim(v_item->>'vendor')),'')
         AND (e.amount=v_selected OR t.net_amount=v_net
           OR t.gross_amount=v_gross);
     IF v_hit>0 THEN
       v_possible:=v_possible||jsonb_build_array(jsonb_build_object(
         'row',v_i+1,'code','possible_cross_file_overlap',
         'matching_records',v_hit));
     END IF;
   END IF;
 END LOOP;
 RETURN jsonb_build_object('success',true,'read_only',true,
   'database_writes',0,'submitted',v_i,'new_rows',v_new,
   'already_posted',v_existing,
   'id_conflicts',v_conflicts,'possible_overlaps',v_possible,
   'requires_manual_review',jsonb_array_length(v_conflicts)>0
      OR jsonb_array_length(v_possible)>0,
   'scope','Existing BusinessPilot expense records only; POS, bank and external accounting sources are not reconciled.',
   'partial_data',true);
END
$fn$;
COMMIT;
