-- BusinessPilot 044D — owner-authorized read-only transaction review history.
-- No canonical or audit records are changed by this function.
BEGIN;

CREATE OR REPLACE FUNCTION public.get_business_review_history(
  p_business_id uuid,
  p_limit integer DEFAULT 20,
  p_offset integer DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_items jsonb;
  v_count integer;
BEGIN
  IF p_business_id IS NULL
     OR p_limit IS NULL OR p_limit < 1 OR p_limit > 50
     OR p_offset IS NULL OR p_offset < 0 OR p_offset > 10000
  THEN
    RAISE EXCEPTION 'Invalid review history request'
      USING ERRCODE = '22023';
  END IF;

  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.businesses b
    WHERE b.id = p_business_id AND b.owner_id = auth.uid()
  ) THEN
    RAISE EXCEPTION 'Business access denied'
      USING ERRCODE = '42501';
  END IF;

  WITH review_page AS (
    SELECT
      e.id, e.transaction_id, e.created_at, e.new_state, e.previous_state,
      e.reason, e.actor_user_id,
      t.external_transaction_id, t.transaction_date,
      t.transaction_type, t.currency, t.total_amount,
      t.reporting_state, t.is_cancelled,
      s.display_name AS source_name, s.source_kind
    FROM public.business_sales_review_events e
    JOIN public.business_sales_transactions t
      ON t.id = e.transaction_id AND t.business_id = e.business_id
    JOIN public.business_data_sources s
      ON s.id = t.source_id AND s.business_id = e.business_id
    WHERE e.business_id = p_business_id
    ORDER BY e.created_at DESC, e.id DESC
    LIMIT p_limit + 1 OFFSET p_offset
  ), counted AS (
    SELECT count(*)::integer AS n FROM review_page
  ), page_json AS (
    SELECT coalesce(jsonb_agg(
      jsonb_build_object(
        'event_id', p.id,
        'transaction_id', p.transaction_id,
        'external_transaction_id', p.external_transaction_id,
        'transaction_date', p.transaction_date,
        'reviewed_at', p.created_at,
        'previous_state', p.previous_state,
        'decision', p.new_state,
        'current_state', p.reporting_state,
        'reason', p.reason,
        'reviewed_by_owner', p.actor_user_id = (
          SELECT b.owner_id FROM public.businesses b WHERE b.id = p_business_id
        ),
        'transaction_type', p.transaction_type,
        'currency', p.currency,
        'total_amount', p.total_amount,
        'is_cancelled', p.is_cancelled,
        'source_name', p.source_name,
        'source_kind', p.source_kind
      ) ORDER BY p.created_at DESC,p.id DESC
    ), '[]'::jsonb) AS rows
    FROM (SELECT * FROM review_page ORDER BY created_at DESC,id DESC LIMIT p_limit) p
  )
  SELECT j.rows,c.n INTO v_items,v_count FROM page_json j CROSS JOIN counted c;

  RETURN jsonb_build_object(
    'success',true,
    'read_only',true,
    'database_writes',0,
    'page_limit',p_limit,
    'page_offset',p_offset,
    'more_available',v_count > p_limit,
    'rows',coalesce(v_items,'[]'::jsonb)
  );
END
$function$;

REVOKE ALL ON FUNCTION public.get_business_review_history(uuid,integer,integer)
  FROM PUBLIC,anon,authenticated,service_role;

GRANT EXECUTE ON FUNCTION public.get_business_review_history(uuid,integer,integer)
  TO authenticated;
COMMIT;
