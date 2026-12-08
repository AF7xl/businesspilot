-- Add read-only date quality warning to monthly expense analytics.
-- No existing financial dates or posted rows are modified.
BEGIN;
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
    'date_quality',coalesce((
      SELECT jsonb_build_object(
        'suspected_day_month_inversion',true,
        'affected_count',c.n,
        'same_day',c.day_of_month,
        'month_count',c.month_count,
        'source_group','VAT worksheet posting',
        'read_only',true)
      FROM (
        SELECT description,currency,
          extract(day FROM expense_date)::int day_of_month,
          count(*) AS n,
          count(DISTINCT to_char(expense_date,'YYYY-MM')) AS month_count
        FROM public.business_expenses
        WHERE business_id=p_business_id AND description LIKE 'VAT worksheet (%'
        GROUP BY description,currency,extract(day FROM expense_date)::int
      ) c
      WHERE c.n>=8 AND c.month_count>=4
        AND c.n*10>=4*(
          SELECT count(*) FROM public.business_expenses e
          WHERE e.business_id=p_business_id
           AND e.description=c.description AND e.currency=c.currency)
      ORDER BY c.n DESC LIMIT 1
    ),jsonb_build_object('suspected_day_month_inversion',false,
        'read_only',true)),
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
COMMIT;
