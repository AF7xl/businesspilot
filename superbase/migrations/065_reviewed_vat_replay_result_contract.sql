-- Keep idempotent reviewed-batch replay contract identical to first import.
BEGIN;
CREATE OR REPLACE FUNCTION public.import_business_vat_expenses_reviewed(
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
       'vat_breakdown_saved',true,'reconciled',true) AS data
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


COMMIT;
