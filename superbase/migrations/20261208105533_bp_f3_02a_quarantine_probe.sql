-- F3.2a: staging-only synthetic quarantine transport probe.
-- Bucket creation is supported SQL per Storage creating-buckets docs.
-- Do not write storage.objects metadata directly. No client read/update/delete.
-- This is NOT a verified-file or scanning pipeline. No real uploads allowed by UI.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('bp-f3-probe','bp-f3-probe',false,4096,array['text/csv']);

create function bp_ingest.prepare_storage_probe(p_business_id uuid,p_intent_key uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  u uuid:=auth.uid(); s uuid; r jsonb;
  payload text:=E'date,category,amount\n2026-10-02,Fuel,105.00\n';
begin
  if u is null or coalesce(auth.jwt()->>'is_anonymous','false')='true' then
    raise exception 'Not authorized' using errcode='42501';
  end if;
  perform 1 from public.businesses where id=p_business_id and owner_id=u for update;
  if not found then raise exception 'Not authorized' using errcode='42501'; end if;
  insert into public.business_data_sources(business_id,source_key,source_kind,display_name)
    values(p_business_id,'f3:storage-probe','spreadsheet','Synthetic storage transport probe')
    on conflict (business_id,source_key) do nothing;
  select id into s from public.business_data_sources
    where business_id=p_business_id and source_key='f3:storage-probe'
      and source_kind='spreadsheet' and status='active';
  if s is null then raise exception 'Probe unavailable' using errcode='22023'; end if;
  r:=bp_ingest.reserve_upload(p_business_id,s,'probe.csv','text/csv',
    octet_length(payload),encode(sha256(convert_to(payload,'UTF8')),'hex'),p_intent_key);
  return r||jsonb_build_object('bucket','bp-f3-probe',
    'object_key',p_business_id::text||'/'||(r->>'upload_id')||'/probe.csv',
    'synthetic_only',true);
end $$;
revoke all on function bp_ingest.prepare_storage_probe(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function bp_ingest.prepare_storage_probe(uuid,uuid) to authenticated;
create function public.bp_prepare_storage_probe(p_business_id uuid,p_intent_key uuid)
returns jsonb language sql security invoker set search_path='' as $$
  select bp_ingest.prepare_storage_probe(p_business_id,p_intent_key)
$$;
revoke all on function public.bp_prepare_storage_probe(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.bp_prepare_storage_probe(uuid,uuid) to authenticated;

create function bp_ingest.can_insert_probe(p_object_key text)
returns boolean language sql volatile security definer set search_path='' as $$
  select auth.uid() is not null
    and coalesce(auth.jwt()->>'is_anonymous','false')<>'true'
    and exists (
      select 1 from bp_ingest.upload_intents i
      join public.businesses b on b.id=i.business_id and b.owner_id=auth.uid()
      join public.business_data_sources s on s.id=i.source_id and s.business_id=i.business_id
      where i.created_by=auth.uid() and i.expires_at>clock_timestamp()
        and s.source_key='f3:storage-probe' and s.source_kind='spreadsheet' and s.status='active'
        and i.file_name='probe.csv' and i.media_type='text/csv'
        and i.declared_bytes=octet_length(E'date,category,amount\n2026-10-02,Fuel,105.00\n')
        and i.client_sha256=encode(sha256(convert_to(E'date,category,amount\n2026-10-02,Fuel,105.00\n','UTF8')),'hex')
        and p_object_key=i.business_id::text||'/'||i.id::text||'/probe.csv'
    )
$$;
revoke all on function bp_ingest.can_insert_probe(text) from public,anon,authenticated,service_role;
grant execute on function bp_ingest.can_insert_probe(text) to authenticated;
create policy bp_f3_probe_insert_only on storage.objects
  for insert to authenticated with check (
    bucket_id='bp-f3-probe' and bp_ingest.can_insert_probe(name)
  );
-- Restrictive policies prevent later generic policies from accidentally granting access.
create policy bp_f3_probe_no_select on storage.objects as restrictive
  for select to public using (bucket_id is distinct from 'bp-f3-probe');
create policy bp_f3_probe_no_update on storage.objects as restrictive
  for update to public using (bucket_id is distinct from 'bp-f3-probe')
  with check (bucket_id is distinct from 'bp-f3-probe');
create policy bp_f3_probe_no_delete on storage.objects as restrictive
  for delete to public using (bucket_id is distinct from 'bp-f3-probe');
create policy bp_f3_probe_scope on storage.objects as restrictive
  for insert to authenticated with check (
    case when bucket_id='bp-f3-probe' then bp_ingest.can_insert_probe(name) else true end
  );
create policy bp_f3_probe_anon_deny on storage.objects as restrictive
  for insert to anon with check (bucket_id is distinct from 'bp-f3-probe');

create function bp_ingest.storage_probe_status(p_business_id uuid,p_upload_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); i bp_ingest.upload_intents%rowtype; present boolean;
begin
  if u is null or coalesce(auth.jwt()->>'is_anonymous','false')='true' then
    raise exception 'Not authorized' using errcode='42501';
  end if;
  select x.* into i from bp_ingest.upload_intents x
    join public.businesses b on b.id=x.business_id and b.owner_id=u
    join public.business_data_sources s on s.id=x.source_id and s.business_id=x.business_id
    where x.business_id=p_business_id and x.id=p_upload_id and x.created_by=u
      and s.source_key='f3:storage-probe' and x.file_name='probe.csv';
  if not found then raise exception 'Not authorized' using errcode='42501'; end if;
  select exists(select 1 from storage.objects o where o.bucket_id='bp-f3-probe'
    and o.name=i.business_id::text||'/'||i.id::text||'/probe.csv'
    and o.archived_at is null and not o.is_delete_marker) into present;
  return jsonb_build_object('upload_id',i.id,'object_metadata_present',present,
    'status',case when present then 'quarantined_unverified'
      when i.expires_at<=clock_timestamp() then 'expired' else 'reserved' end,
    'file_bytes_verified',false,'scan_verified',false,'processing_enabled',false);
end $$;
revoke all on function bp_ingest.storage_probe_status(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function bp_ingest.storage_probe_status(uuid,uuid) to authenticated;
create function public.bp_storage_probe_status(p_business_id uuid,p_upload_id uuid)
returns jsonb language sql security invoker set search_path='' as $$
  select bp_ingest.storage_probe_status(p_business_id,p_upload_id)
$$;
revoke all on function public.bp_storage_probe_status(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.bp_storage_probe_status(uuid,uuid) to authenticated;
