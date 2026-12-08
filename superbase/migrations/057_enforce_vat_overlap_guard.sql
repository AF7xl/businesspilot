-- Server-enforced VAT import overlap guard. Read-only preflight is repeated
-- after taking the tenant lock, avoiding the preview/import TOCTOU race.
BEGIN;
CREATE OR REPLACE FUNCTION public.import_business_vat_expenses(
 p_business_id uuid,p_batch_id uuid,p_file_name text,
 p_rows jsonb,p_basis text
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE
 v_entry jsonb;
 v_clean jsonb:='[]'::jsonb;
 v_net numeric(18,4);v_tax numeric(18,4);v_gross numeric(18,4);
 v_selected numeric(18,4);
 v_id uuid;
 v_saved public.business_expense_tax_details%ROWTYPE;
 v_result jsonb;
 v_preflight jsonb;
 v_owner uuid;
BEGIN
 IF p_basis NOT IN ('gross','net') OR p_basis IS NULL OR
   jsonb_typeof(p_rows) IS DISTINCT FROM 'array' OR
   jsonb_array_length(p_rows) NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Invalid VAT import' USING ERRCODE='22023';
 END IF;
 FOR v_entry IN SELECT value FROM jsonb_array_elements(p_rows) LOOP
   IF jsonb_typeof(v_entry)<>'object' OR
      coalesce(v_entry->>'net_amount','') !~ '^[0-9]{1,14}([.][0-9]{1,4})?$' OR
      coalesce(v_entry->>'vat_amount','') !~ '^[0-9]{1,14}([.][0-9]{1,4})?$' OR
      coalesce(v_entry->>'gross_amount','') !~ '^[0-9]{1,14}([.][0-9]{1,4})?$'
   THEN
      RAISE EXCEPTION 'Invalid VAT values' USING ERRCODE='22023';
   END IF;
   v_net:=(v_entry->>'net_amount')::numeric;
   v_tax:=(v_entry->>'vat_amount')::numeric;
   v_gross:=(v_entry->>'gross_amount')::numeric;
   IF v_net<=0 OR v_gross<=0 OR abs(v_net+v_tax-v_gross)>0.02 THEN
      RAISE EXCEPTION 'VAT amounts do not reconcile'
        USING ERRCODE='22023';
   END IF;
   v_selected:=CASE WHEN p_basis='gross' THEN v_gross ELSE v_net END;
   IF (v_entry->>'amount')::numeric IS DISTINCT FROM v_selected THEN
      RAISE EXCEPTION 'Selected expense value differs from tax breakdown'
        USING ERRCODE='22023';
   END IF;
   v_clean:=v_clean||jsonb_build_array(
     jsonb_build_object(
       'external_id',v_entry->>'external_id',
       'date',v_entry->>'date','amount',v_selected::text,
       'currency',v_entry->>'currency',
       'category',v_entry->>'category',
       'vendor',v_entry->>'vendor',
       'description',v_entry->>'description'
     )
   );
 END LOOP;
 -- Serialize this approval decision with other expense imports. Client-side
 -- preflights are advisory and may be stale; enforce again under owner lock.
 SELECT b.owner_id INTO v_owner FROM public.businesses b
   WHERE b.id=p_business_id FOR UPDATE OF b;
 IF auth.uid() IS NULL OR v_owner IS DISTINCT FROM auth.uid() THEN
   RAISE EXCEPTION 'Business access denied' USING ERRCODE='42501';
 END IF;
 v_preflight:=public.preview_business_vat_expense_import(
   p_business_id,p_rows,p_basis);
 IF coalesce((v_preflight->>'requires_manual_review')::boolean,true) THEN
   RAISE EXCEPTION 'Possible duplicate or conflicting VAT expense requires reconciliation'
     USING ERRCODE='23505';
 END IF;
 -- In the SAME database transaction, existing owner-scoped atomic expense
 -- import locks the business and handles replay/conflicts.
 v_result:=public.import_business_expenses(
   p_business_id,p_batch_id,p_file_name,v_clean);
 FOR v_entry IN SELECT value FROM jsonb_array_elements(p_rows) LOOP
   SELECT e.id INTO v_id FROM public.business_expenses e
    WHERE e.business_id=p_business_id
      AND e.external_id=v_entry->>'external_id';
   IF v_id IS NULL THEN
      RAISE EXCEPTION 'Imported expense could not be located';
   END IF;
   SELECT * INTO v_saved FROM public.business_expense_tax_details
     WHERE expense_id=v_id;
   IF FOUND THEN
     IF v_saved.net_amount<>(v_entry->>'net_amount')::numeric OR
        v_saved.vat_amount<>(v_entry->>'vat_amount')::numeric OR
        v_saved.gross_amount<>(v_entry->>'gross_amount')::numeric OR
        v_saved.amount_basis<>p_basis THEN
        RAISE EXCEPTION 'Existing expense has conflicting VAT details'
          USING ERRCODE='23505';
     END IF;
   ELSE
     INSERT INTO public.business_expense_tax_details(
        expense_id,business_id,net_amount,vat_amount,gross_amount,amount_basis)
     VALUES(v_id,p_business_id,(v_entry->>'net_amount')::numeric,
       (v_entry->>'vat_amount')::numeric,(v_entry->>'gross_amount')::numeric,p_basis);
   END IF;
 END LOOP;
 RETURN v_result||jsonb_build_object('vat_breakdown_saved',true);
END;
$fn$;

COMMIT;
