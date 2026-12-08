begin;
do $test$
declare
  u1 uuid:=gen_random_uuid(); u2 uuid:=gen_random_uuid();
  b1 uuid:=gen_random_uuid(); b2 uuid:=gen_random_uuid();
  k uuid:=gen_random_uuid(); r jsonb; s jsonb; path text;
begin
  insert into auth.users(id,email) values (u1,u1::text||'@example.invalid'),(u2,u2::text||'@example.invalid');
  insert into public.businesses(id,owner_id,name,currency) values
    (b1,u1,'Synthetic F3.2 A','AED'),(b2,u2,'Synthetic F3.2 B','AED');
  perform set_config('request.jwt.claim.sub',u1::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u1,'role','authenticated','is_anonymous',false)::text,true);
  execute 'set local role authenticated';
  r:=public.bp_prepare_storage_probe(b1,k); path:=r->>'object_key';
  if r->>'status'<>'reserved' or r->>'processing_enabled'<>'false'
    or not bp_ingest.can_insert_probe(path) then raise exception 'Probe denied'; end if;
  s:=public.bp_prepare_storage_probe(b1,k);
  if s->>'upload_id' is distinct from r->>'upload_id' or s->>'replayed'<>'true'
    then raise exception 'Retry failed'; end if;
  if bp_ingest.can_insert_probe(path||'.csv') or bp_ingest.can_insert_probe(b2::text||'/'||(r->>'upload_id')||'/probe.csv')
    then raise exception 'Arbitrary key accepted'; end if;
  s:=public.bp_storage_probe_status(b1,(r->>'upload_id')::uuid);
  if s->>'status'<>'reserved' or s->>'object_metadata_present'<>'false'
    or s->>'scan_verified'<>'false' then raise exception 'False receipt'; end if;
  begin
    perform public.bp_prepare_storage_probe(b2,gen_random_uuid());
    raise exception 'Cross-tenant prepare accepted';
  exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claim.sub',u2::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u2,'role','authenticated','is_anonymous',false)::text,true);
  if bp_ingest.can_insert_probe(path) then raise exception 'Cross-tenant object key accepted'; end if;
  begin
    perform public.bp_storage_probe_status(b1,(r->>'upload_id')::uuid);
    raise exception 'Cross-tenant status accepted';
  exception when insufficient_privilege then null; end;
  execute 'reset role';
  update bp_ingest.upload_intents set created_at=clock_timestamp()-interval '20 minutes',
    expires_at=clock_timestamp()-interval '1 minute' where id=(r->>'upload_id')::uuid;
  perform set_config('request.jwt.claim.sub',u1::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u1,'role','authenticated','is_anonymous',false)::text,true);
  execute 'set local role authenticated';
  if bp_ingest.can_insert_probe(path) then raise exception 'Expired object key accepted'; end if;
  execute 'reset role';
  execute 'set local role anon';
  begin
    perform public.bp_prepare_storage_probe(b1,gen_random_uuid());
    raise exception 'Anonymous prepare accepted';
  exception when insufficient_privilege then null; end;
  execute 'reset role';
  if (select public from storage.buckets where id='bp-f3-probe') is distinct from false
    or (select file_size_limit from storage.buckets where id='bp-f3-probe')<>4096
    then raise exception 'Unsafe bucket config'; end if;
end $test$;
select 'F3_STORAGE_PROBE_POLICY_PASS' as result;
rollback;
