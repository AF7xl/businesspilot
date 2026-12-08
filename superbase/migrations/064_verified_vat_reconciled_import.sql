-- An owner-verified same-file VAT reconciliation import. The legacy import
-- path stays strict. No client-controllable flag bypasses the preflight.
BEGIN;
CREATE SCHEMA IF NOT EXISTS bp_private;
REVOKE ALL ON SCHEMA bp_private FROM PUBLIC,anon,authenticated,service_role;
CREATE TABLE public.business_vat_reconciled_batches(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 business_id uuid NOT NULL REFERENCES public.businesses(id),
 batch_id uuid NOT NULL,
 file_name text NOT NULL,
 source_hash text NOT NULL,
 basis text NOT NULL CHECK(basis IN('gross','net')),
 submitted_count integer NOT NULL CHECK(submitted_count BETWEEN 2 AND 100),
 excluded_count integer NOT NULL CHECK(excluded_count BETWEEN 0 AND 99),
 decision_ids jsonb NOT NULL,
 approved_by uuid NOT NULL REFERENCES auth.users(id),
 created_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(business_id,batch_id)
);
ALTER TABLE public.business_vat_reconciled_batches ENABLE ROW LEVEL SECURITY;
CREATE POLICY vat_reconciled_batches_owner_read ON public.business_vat_reconciled_batches
 FOR SELECT TO authenticated USING(EXISTS(
  SELECT 1 FROM public.businesses b WHERE b.id=business_id
    AND b.owner_id=(SELECT auth.uid())));
REVOKE ALL ON public.business_vat_reconciled_batches FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.business_vat_reconciled_batches TO authenticated;

CREATE FUNCTION bp_private.import_business_expenses_approved(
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

  -- Called only after the public reviewed VAT RPC verifies exact file matches.
  -- This private function is not executable by authenticated users.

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


CREATE FUNCTION public.import_business_vat_expenses_reviewed(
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
 v_source_hash text;v_existing public.business_vat_reconciled_batches%ROWTYPE;
 v_pos jsonb;v_decision public.business_vat_overlap_decisions%ROWTYPE;
 v_dropped integer[]:=ARRAY[]::integer[];v_decisions jsonb:='[]'::jsonb;
 v_errors jsonb;v_overlaps jsonb;v_accepted jsonb:='[]'::jsonb;
 v_source_count integer;v_pos_idx integer;v_matching integer;
 v_excluded_count integer:=0;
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
 -- Existing reviewed batches are immutable and idempotent.
 v_source_hash:=md5(p_rows::text);
 SELECT * INTO v_existing FROM public.business_vat_reconciled_batches
 WHERE business_id=p_business_id AND batch_id=p_batch_id;
 IF FOUND THEN
   IF v_existing.source_hash<>v_source_hash OR v_existing.basis<>p_basis
     OR v_existing.file_name<>p_file_name THEN
     RAISE EXCEPTION 'Reviewed batch ID reused for different data'
       USING ERRCODE='22023';
   END IF;
   SELECT * INTO v_result FROM (
     SELECT jsonb_build_object('success',true,'replayed',true,
       'batch_id',b.id,'submitted',v_existing.submitted_count,
       'imported',b.imported_count,'skipped',b.skipped_count,
       'excluded',v_existing.excluded_count,
       'reviewed_decisions',v_existing.decision_ids,
       'vat_breakdown_saved',true) AS data
     FROM public.business_expense_import_batches b
     WHERE b.id=p_batch_id AND b.business_id=p_business_id
   ) x;
   -- The return variable is jsonb: populate it explicitly from stored rows.
   IF v_result IS NULL THEN RAISE EXCEPTION 'Missing reviewed batch records'; END IF;
   RETURN v_result;
 END IF;
 -- Never attach a new reviewed audit to an earlier standard import batch.
 IF EXISTS(SELECT 1 FROM public.business_expense_import_batches b
   WHERE b.business_id=p_business_id AND b.id=p_batch_id) THEN
   RAISE EXCEPTION 'Batch already used without this reviewed approval'
     USING ERRCODE='22023';
 END IF;
 v_source_count:=jsonb_array_length(p_rows);
 v_preflight:=public.preview_business_vat_expense_import(
   p_business_id,p_rows,p_basis);
 v_errors:=v_preflight->'id_conflicts';
 v_overlaps:=v_preflight->'possible_overlaps';
 IF jsonb_array_length(v_errors)>0 OR jsonb_array_length(v_overlaps)=0 THEN
   RAISE EXCEPTION 'Reconciliation not eligible for this import'
     USING ERRCODE='23505';
 END IF;
 -- Decisions must be for the exact business, basis, complete payload and
 -- *server-computed* candidate pairs, never arbitrary client-selected IDs.
 FOR v_pos IN SELECT value FROM jsonb_array_elements(v_overlaps) LOOP
   IF v_pos->>'code'<>'possible_within_file_overlap' THEN
     RAISE EXCEPTION 'Cross-source overlap still requires reconciliation'
       USING ERRCODE='23505';
   END IF;
   v_pos_idx:=(v_pos->>'row')::integer;
   v_matching:=(v_pos->>'matching_source_row')::integer;
   SELECT * INTO v_decision FROM public.business_vat_overlap_decisions d
    WHERE d.business_id=p_business_id AND d.source_hash=v_source_hash
      AND d.basis=p_basis AND d.source_row=v_pos_idx
      AND d.matching_source_row=v_matching
      AND d.external_id=(p_rows->(v_pos_idx-2)->>'external_id')
      AND d.matching_external_id=(p_rows->(v_matching-2)->>'external_id')
    ORDER BY d.revision DESC LIMIT 1;
   IF NOT FOUND OR v_decision.decision='needs_review' THEN
     RAISE EXCEPTION 'Unresolved VAT duplicate candidate requires approval'
       USING ERRCODE='23505';
   END IF;
   IF v_decision.decision='confirmed_duplicate' THEN
     -- The repeated row is excluded, never physically deleted from source.
     IF v_matching=ANY(v_dropped) THEN
       RAISE EXCEPTION 'Cannot resolve duplicate against an excluded row'
         USING ERRCODE='23505';
     END IF;
     v_dropped:=array_append(v_dropped,v_pos_idx);
   ELSIF v_decision.decision='separate_purchase' THEN
     IF v_decision.evidence_reference IS NULL OR
       length(v_decision.evidence_reference)<5 THEN
       RAISE EXCEPTION 'Distinct purchase requires supporting reference'
         USING ERRCODE='23505';
     END IF;
   ELSE
     RAISE EXCEPTION 'Invalid reconciliation state' USING ERRCODE='23505';
   END IF;
   v_decisions:=v_decisions||jsonb_build_array(v_decision.id);
 END LOOP;
 v_excluded_count:=coalesce(array_length(v_dropped,1),0);
 IF v_excluded_count>=v_source_count THEN
   RAISE EXCEPTION 'No accepted expense rows remain' USING ERRCODE='22023';
 END IF;
 -- Reject multiple candidate relationships for the same excluded record;
 -- otherwise an approval could ambiguously represent different purchases.
 IF (SELECT count(DISTINCT x) FROM unnest(v_dropped) x)<>v_excluded_count THEN
   RAISE EXCEPTION 'Conflicting duplicate resolutions' USING ERRCODE='23505';
 END IF;
 FOR v_pos_idx IN 2..v_source_count+1 LOOP
   IF v_pos_idx<>ALL(v_dropped) THEN
     v_accepted:=v_accepted||jsonb_build_array(p_rows->(v_pos_idx-2));
   END IF;
 END LOOP;
 -- Preserve original row shape before all protected expense validations.
 v_clean:='[]'::jsonb;
 FOR v_entry IN SELECT value FROM jsonb_array_elements(v_accepted) LOOP
   v_selected:=CASE WHEN p_basis='gross'
     THEN (v_entry->>'gross_amount')::numeric
     ELSE (v_entry->>'net_amount')::numeric END;
   v_clean:=v_clean||jsonb_build_array(jsonb_build_object(
     'external_id',v_entry->>'external_id',
     'date',v_entry->>'date','amount',v_selected::text,
     'currency',v_entry->>'currency','category',v_entry->>'category',
     'vendor',v_entry->>'vendor','description',v_entry->>'description'));
 END LOOP;
 -- In the SAME database transaction, existing owner-scoped atomic expense
 -- import locks the business and handles replay/conflicts.
 v_result:=bp_private.import_business_expenses_approved(
   p_business_id,p_batch_id,p_file_name,v_clean);
 FOR v_entry IN SELECT value FROM jsonb_array_elements(v_accepted) LOOP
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
 INSERT INTO public.business_vat_reconciled_batches(
   business_id,batch_id,file_name,source_hash,basis,
   submitted_count,excluded_count,decision_ids,approved_by)
 VALUES(p_business_id,p_batch_id,p_file_name,v_source_hash,p_basis,
   v_source_count,v_excluded_count,v_decisions,auth.uid());
 RETURN v_result||jsonb_build_object(
   'vat_breakdown_saved',true,'submitted',v_source_count,
   'excluded',v_excluded_count,'reviewed_decisions',v_decisions,
   'reconciled',true);
END;
$fn$;


REVOKE ALL ON FUNCTION bp_private.import_business_expenses_approved(
 uuid,uuid,text,jsonb) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.import_business_vat_expenses_reviewed(
 uuid,uuid,text,jsonb,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.import_business_vat_expenses_reviewed(
 uuid,uuid,text,jsonb,text) TO authenticated;
COMMIT;
