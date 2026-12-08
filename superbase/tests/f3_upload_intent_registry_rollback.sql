begin;
-- Synthetic fixtures only. Run inside an enclosing rollback transaction.
do $test$
declare
  u1 uuid := gen_random_uuid(); u2 uuid := gen_random_uuid();
  b1 uuid := gen_random_uuid(); b2 uuid := gen_random_uuid();
  s1 uuid := gen_random_uuid(); s2 uuid := gen_random_uuid();
  k uuid := gen_random_uuid();
  h text := repeat('a',64); r jsonb; replay jsonb; i integer;
begin
  insert into auth.users(id,email) values
    (u1,u1::text||'@example.invalid'),(u2,u2::text||'@example.invalid');
  insert into public.businesses(id,owner_id,name,currency) values
    (b1,u1,'Synthetic F3 A','AED'),(b2,u2,'Synthetic F3 B','AED');
  insert into public.business_data_sources(id,business_id,source_key,source_kind,display_name)
    values(s1,b1,'synthetic-f3-a','spreadsheet','Synthetic A'),
          (s2,b2,'synthetic-f3-b','spreadsheet','Synthetic B');
  perform set_config('request.jwt.claim.sub',u1::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u1,'role','authenticated',
    'is_anonymous',false)::text,true);
  execute 'set local role authenticated';
  r:=public.bp_reserve_upload_intent(b1,s1,'sample.csv','text/csv',100,h,k);
  if r->>'status'<>'reserved' or r->>'file_bytes_verified'<>'false'
     or r->>'processing_enabled'<>'false' or r->>'replayed'<>'false' then
    raise exception 'Reservation failed';
  end if;
  replay:=public.bp_reserve_upload_intent(b1,s1,'sample.csv','text/csv',100,h,k);
  if replay->>'upload_id' is distinct from r->>'upload_id'
     or replay->>'replayed'<>'true' then raise exception 'Replay failed'; end if;
  begin
    perform public.bp_reserve_upload_intent(b1,s1,'sample.csv','text/csv',101,h,k);
    raise exception 'Conflicting replay accepted';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.bp_reserve_upload_intent(b2,s2,'sample.csv','text/csv',100,h,k);
    raise exception 'Cross-tenant intent accepted';
  exception when insufficient_privilege then null; end;
  begin
    perform public.bp_reserve_upload_intent(b1,s2,'sample.csv','text/csv',100,h,k);
    raise exception 'Cross-tenant source accepted';
  exception when insufficient_privilege then null; end;
  begin
    perform public.bp_reserve_upload_intent(b1,s1,'../sample.csv','text/csv',100,h,gen_random_uuid());
    raise exception 'Path accepted';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.bp_reserve_upload_intent(b1,s1,'sample.csv','text/csv',52428801,h,gen_random_uuid());
    raise exception 'Oversize accepted';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.bp_reserve_upload_intent(b1,s1,'sample.csv','text/csv',100,'bad',gen_random_uuid());
    raise exception 'Invalid hash accepted';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.bp_reserve_upload_intent(b1,s1,'sample.xlsx','text/csv',100,h,gen_random_uuid());
    raise exception 'Media mismatch accepted';
  exception when invalid_parameter_value then null; end;
  begin
    perform count(*) from bp_ingest.upload_intents;
    raise exception 'Direct registry read accepted';
  exception when insufficient_privilege then null; end;
  for i in 1..9 loop
    perform public.bp_reserve_upload_intent(b1,s1,'sample.csv','text/csv',100,h,gen_random_uuid());
  end loop;
  begin
    perform public.bp_reserve_upload_intent(b1,s1,'sample.csv','text/csv',100,h,gen_random_uuid());
    raise exception 'Quota bypass';
  exception when invalid_parameter_value then null; end;
  execute 'reset role';
  update bp_ingest.upload_intents set created_at=clock_timestamp()-interval '20 minutes',
    expires_at=clock_timestamp()-interval '1 minute' where id=(r->>'upload_id')::uuid;
  execute 'set local role authenticated';
  replay:=public.bp_reserve_upload_intent(b1,s1,'sample.csv','text/csv',100,h,k);
  if replay->>'status'<>'expired' or replay->>'upload_id' is distinct from r->>'upload_id' then
    raise exception 'Expired intent replay revived';
  end if;
  perform public.bp_reserve_upload_intent(b1,s1,'sample.csv','text/csv',100,h,gen_random_uuid());
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u1,'role','authenticated',
    'is_anonymous',true)::text,true);
  begin
    perform public.bp_reserve_upload_intent(b1,s1,'sample.csv','text/csv',100,h,k);
    raise exception 'Anonymous-auth session accepted';
  exception when insufficient_privilege then null; end;
  execute 'reset role';
  execute 'set local role anon';
  begin
    perform public.bp_reserve_upload_intent(b1,s1,'sample.csv','text/csv',100,h,k);
    raise exception 'Anon RPC accepted';
  exception when insufficient_privilege then null; end;
  execute 'reset role';
  if (select count(*) from bp_ingest.upload_intents where business_id=b1)<>11
     or exists(select 1 from bp_ingest.upload_intents where business_id=b2) then
    raise exception 'Unexpected reservation count';
  end if;
end $test$;
rollback;
