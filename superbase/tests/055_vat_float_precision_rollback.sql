-- Milestone 2 VAT float artifacts: rollback-only on BusinessPilot-staging.
BEGIN;
DO $test$
DECLARE v_business uuid;v_owner uuid;v_dataset uuid;
 v_review jsonb;v_detail jsonb;v_corrected jsonb;
BEGIN
 IF public.bp_normalize_source_decimal('5.952499999999997','dot') <> '5.9525'
   OR public.bp_normalize_source_decimal('2.549999999999998','dot') <> '2.5500'
   OR public.bp_normalize_source_decimal('180.00150000000002','dot') <> '180.0015'
   OR public.bp_normalize_source_decimal('0.9525000000000001','dot') <> '0.9525'
 THEN RAISE EXCEPTION 'Precision-tail normalization mismatch'; END IF;
 IF public.bp_normalize_source_decimal('5.95251','dot') IS NOT NULL
   OR public.bp_normalize_source_decimal('180.00150001','dot') IS NOT NULL
   OR public.bp_normalize_source_decimal('5%','dot') IS NOT NULL
   OR public.bp_normalize_source_decimal('1,23,4','dot') IS NOT NULL
 THEN RAISE EXCEPTION 'Unsafe numeric precision accepted'; END IF;
 SELECT id,owner_id INTO v_business,v_owner FROM public.businesses LIMIT 1;
 IF v_business IS NULL THEN RAISE EXCEPTION 'No staging business'; END IF;
 INSERT INTO public.business_uploaded_datasets(
  business_id,uploaded_by,file_name,sheet_name,column_names,data_rows,
  column_profile,row_count,payload_hash)
 VALUES(v_business,v_owner,'float-noise-fixture.csv','VAT sample',
  '["DATE","EXPENSE","WHERE","INV AMT","VAT","TOT AMOUNT"]'::jsonb,
  '[["2026-02-10T00:18:48.000","Petrol","Station","174.049","5.952499999999997","180.00150000000002"],["2026-02-11T00:18:48.000","Fuel","Station","100","5.95251","105.95251"]]'::jsonb,
  '[]'::jsonb,2,md5(random()::text)) RETURNING id INTO v_dataset;
 PERFORM set_config('request.jwt.claim.sub',v_owner::text,true);
 v_review:=public.save_business_dataset_review(v_business,v_dataset,
  'expenses','dot','["date","description","supplier","money","money","money"]'::jsonb);
 IF (v_review->>'accepted_rows')::integer<>1 OR
  (v_review->>'quarantined_rows')::integer<>1 THEN
  RAISE EXCEPTION 'Expected one review and one quarantine: %',v_review;
 END IF;
 v_detail:=public.get_business_dataset_review_detail(v_business,
  (v_review->>'review_id')::uuid);
 IF v_detail->'rows'->0->'values'->>4<>'5.9525'
   OR v_detail->'rows'->0->'values'->>5<>'180.0015' THEN
  RAISE EXCEPTION 'Normalized amounts mismatch';
 END IF;
 v_corrected:=public.save_business_dataset_corrections(v_business,
  (v_review->>'review_id')::uuid,
  '[{"row":3,"column":4,"value":"5.9525"},{"row":3,"column":5,"value":"105.9525"}]'::jsonb);
 IF (v_corrected->>'accepted_rows')::integer<>2
   OR (v_corrected->>'quarantined_rows')::integer<>0 THEN
  RAISE EXCEPTION 'Correction was not revalidated: %',v_corrected;
 END IF;
END
$test$;
ROLLBACK;
