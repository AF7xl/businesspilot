-- BusinessPilot Migration 031 — serialize reconciliation decisions per business.
-- Addresses concurrent approval risk in Migration 030.
-- No existing data is modified; the decision function is replaced in place.
-- All other validation, audit and permissions from Migration 030 are preserved.
BEGIN;

DO $check$
BEGIN
  IF to_regprocedure('public.decide_business_sales_transaction(uuid,uuid,uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION 'Migration 030 decision function is missing';
  END IF;
END
$check$;

CREATE OR REPLACE FUNCTION public.decide_business_sales_transaction(
  p_business_id uuid,
  p_transaction_id uuid,
  p_actor_user_id uuid,
  p_decision text,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $fn$
DECLARE
  v_record public.business_sales_transactions%ROWTYPE;
  v_owner uuid;
  v_overlap_count bigint;
BEGIN
  IF p_business_id IS NULL OR p_transaction_id IS NULL OR p_actor_user_id IS NULL THEN
    RAISE EXCEPTION 'Business, transaction and actor are required';
  END IF;

  IF p_decision NOT IN ('approved', 'excluded') OR p_decision IS NULL THEN
    RAISE EXCEPTION 'Decision must be approved or excluded';
  END IF;

  IF p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 12 AND 1000 THEN
    RAISE EXCEPTION 'A 12 to 1000 character review reason is required';
  END IF;

  -- Serialize ALL decisions for one business before checking other sources.
  -- This prevents two concurrent approvals from independently observing
  -- the other transaction as pending and both being approved.
  SELECT b.owner_id INTO v_owner
  FROM public.businesses b
  WHERE b.id = p_business_id
  FOR UPDATE OF b;
  IF v_owner IS NULL OR v_owner <> p_actor_user_id THEN
    RAISE EXCEPTION 'Reviewer must be the business owner';
  END IF;

  SELECT * INTO v_record
  FROM public.business_sales_transactions t
  WHERE t.business_id = p_business_id AND t.id = p_transaction_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Transaction not found in business';
  END IF;

  IF v_record.reporting_state <> 'pending_review' THEN
    RAISE EXCEPTION 'Only pending_review transactions can receive a decision';
  END IF;

  IF p_decision = 'approved' THEN
    IF v_record.is_cancelled THEN
      RAISE EXCEPTION 'Cancelled transactions cannot be approved';
    END IF;

    -- Conservative guard against double counting across canonical sources.
    -- Same date/type/currency/amount is only a *candidate*, not proof.
    -- Reject approval while another non-excluded source transaction matches;
    -- explicit human review/exclusion is required first.
    SELECT count(*) INTO v_overlap_count
    FROM public.business_sales_transactions other
    WHERE other.business_id = p_business_id
      AND other.id <> v_record.id
      AND other.source_id <> v_record.source_id
      AND other.reporting_state <> 'excluded'
      AND other.is_cancelled = false
      AND other.transaction_date = v_record.transaction_date
      AND other.transaction_type = v_record.transaction_type
      AND other.currency = v_record.currency
      AND other.total_amount = v_record.total_amount;
    IF v_overlap_count > 0 THEN
      RAISE EXCEPTION 'Cross-source candidate exists; review and exclude duplicate before approving';
    END IF;
  END IF;

  UPDATE public.business_sales_transactions
     SET reporting_state = p_decision,
         updated_at = now()
   WHERE id = v_record.id AND business_id = p_business_id;

  INSERT INTO public.business_sales_review_events
      (business_id, transaction_id, actor_user_id, previous_state, new_state, reason)
  VALUES (p_business_id, v_record.id, p_actor_user_id,
          v_record.reporting_state, p_decision, btrim(p_reason));

  RETURN jsonb_build_object(
    'success', true,
    'transaction_id', v_record.id,
    'previous_state', v_record.reporting_state,
    'new_state', p_decision,
    'audit_written', true
  );
END;
$fn$;


-- Reassert backend-only permissions after function replacement.
REVOKE ALL ON FUNCTION public.decide_business_sales_transaction(uuid,uuid,uuid,text,text)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.decide_business_sales_transaction(uuid,uuid,uuid,text,text)
  TO service_role;

COMMENT ON FUNCTION public.decide_business_sales_transaction(uuid,uuid,uuid,text,text) IS
  'Backend-only audited decision. Locks the business row to serialize concurrent decisions before checking cross-source overlaps. Caller must bind actor to verified user.';

COMMIT;
