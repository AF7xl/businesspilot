-- BusinessPilot Migration 030: Audited, owner-verified reconciliation decisions.
-- Install-only: no existing transactions are changed.
-- Use only after passing a separate rollback-only functional test.
BEGIN;

CREATE TABLE public.business_sales_review_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL,
  transaction_id uuid NOT NULL,
  actor_user_id uuid NOT NULL,
  previous_state text NOT NULL CHECK (previous_state IN ('pending_review','approved','excluded')),
  new_state text NOT NULL CHECK (new_state IN ('pending_review','approved','excluded')),
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 12 AND 1000),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT business_sales_review_events_transaction_fk
    FOREIGN KEY (business_id, transaction_id)
    REFERENCES public.business_sales_transactions (business_id, id),
  CONSTRAINT business_sales_review_events_actor_fk
    FOREIGN KEY (actor_user_id) REFERENCES auth.users (id),
  CONSTRAINT business_sales_review_events_changed
    CHECK (previous_state <> new_state)
);

CREATE INDEX business_sales_review_events_transaction_idx
  ON public.business_sales_review_events (business_id, transaction_id, created_at DESC);

ALTER TABLE public.business_sales_review_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.business_sales_review_events FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT, INSERT ON public.business_sales_review_events TO service_role;

-- Prevent deleting or rewriting an audit event even if a trusted role receives
-- additional table privileges later. Owners/migration superusers can still manage schema.
CREATE OR REPLACE FUNCTION public.prevent_business_sales_review_event_mutation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $fn$
BEGIN
  RAISE EXCEPTION 'Sales review events are append-only';
END;
$fn$;

CREATE TRIGGER business_sales_review_events_append_only
  BEFORE UPDATE OR DELETE ON public.business_sales_review_events
  FOR EACH ROW EXECUTE FUNCTION public.prevent_business_sales_review_event_mutation();

REVOKE ALL ON FUNCTION public.prevent_business_sales_review_event_mutation()
  FROM PUBLIC, anon, authenticated, service_role;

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

  SELECT b.owner_id INTO v_owner
  FROM public.businesses b WHERE b.id = p_business_id;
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

REVOKE ALL ON FUNCTION public.decide_business_sales_transaction(uuid, uuid, uuid, text, text)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.decide_business_sales_transaction(uuid, uuid, uuid, text, text)
  TO service_role;

COMMENT ON FUNCTION public.decide_business_sales_transaction(uuid,uuid,uuid,text,text) IS
  'Trusted backend only. Backend MUST authenticate the caller and bind p_actor_user_id to verified auth user. Approves/excludes one pending canonical sale and appends audit event atomically. Rejects obvious unresolved cross-source candidates; does not guarantee all duplicates are detected.';

COMMIT;
