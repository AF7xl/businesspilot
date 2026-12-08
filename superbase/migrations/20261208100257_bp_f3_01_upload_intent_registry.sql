-- F3.1: isolated upload reservation registry. Metadata only.
-- Do not expose bp_ingest in the Data API. No Storage or ledger writes.
create schema bp_ingest;
revoke all on schema bp_ingest from public, anon, authenticated, service_role;
grant usage on schema bp_ingest to authenticated;

create table bp_ingest.upload_intents (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete restrict,
  source_id uuid not null,
  created_by uuid not null references auth.users(id) on delete restrict,
  intent_key uuid not null,
  file_name text not null check (length(file_name) between 1 and 255),
  media_type text not null check (media_type in
    ('text/csv','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')),
  declared_bytes bigint not null check (declared_bytes between 1 and 52428800),
  client_sha256 text not null check (client_sha256 ~ '^[a-f0-9]{64}$'),
  created_at timestamptz not null,
  expires_at timestamptz not null check (expires_at > created_at),
  unique (business_id, intent_key),
  unique (business_id, id),
  foreign key (business_id, source_id)
    references public.business_data_sources(business_id, id) on delete restrict
);
create index upload_intents_business_expiry_idx
  on bp_ingest.upload_intents (business_id, expires_at);
alter table bp_ingest.upload_intents enable row level security;
revoke all on table bp_ingest.upload_intents from public, anon, authenticated, service_role;

create function bp_ingest.reserve_upload(
  p_business_id uuid, p_source_id uuid, p_file_name text,
  p_media_type text, p_declared_bytes bigint, p_client_sha256 text,
  p_intent_key uuid
) returns jsonb
language plpgsql security definer set search_path = ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_now timestamptz;
  v_row bp_ingest.upload_intents%rowtype;
  v_replay boolean := false;
begin
  if v_actor is null or coalesce(auth.jwt()->>'is_anonymous','false') = 'true' then
    raise exception 'Not authorized' using errcode = '42501';
  end if;
  if p_business_id is null or p_source_id is null or p_intent_key is null then
    raise exception 'Missing upload identity' using errcode = '22023';
  end if;
  -- Owner check and serialization for idempotency and per-business quota.
  perform 1 from public.businesses b
    where b.id = p_business_id and b.owner_id = v_actor for update;
  if not found then
    raise exception 'Not authorized' using errcode = '42501';
  end if;
  perform 1 from public.business_data_sources s
    where s.business_id = p_business_id and s.id = p_source_id
      and s.source_kind = 'spreadsheet' and s.status = 'active' for share;
  if not found then
    raise exception 'Not authorized for source' using errcode = '42501';
  end if;
  if p_file_name is null or length(p_file_name) not between 1 and 255
     or btrim(p_file_name) <> p_file_name or p_file_name ~ '[[:cntrl:]/]'
     or strpos(p_file_name,chr(92)) > 0
     or p_media_type is null or p_media_type not in
       ('text/csv','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
     or (p_media_type = 'text/csv' and lower(right(p_file_name,4)) <> '.csv')
     or (p_media_type <> 'text/csv' and lower(right(p_file_name,5)) <> '.xlsx')
     or p_declared_bytes is null or p_declared_bytes not between 1 and 52428800
     or p_client_sha256 is null or length(p_client_sha256) <> 64
     or p_client_sha256 !~ '^[a-f0-9]{64}$' then
    raise exception 'Invalid upload metadata' using errcode = '22023';
  end if;
  v_now := clock_timestamp();
  select * into v_row from bp_ingest.upload_intents
    where business_id = p_business_id and intent_key = p_intent_key;
  if found then
    if v_row.source_id <> p_source_id or v_row.created_by <> v_actor
       or v_row.file_name <> p_file_name or v_row.media_type <> p_media_type
       or v_row.declared_bytes <> p_declared_bytes
       or v_row.client_sha256 <> p_client_sha256 then
      raise exception 'Conflicting upload retry' using errcode = '22023';
    end if;
    v_replay := true;
  else
    if (select count(*) from bp_ingest.upload_intents
        where business_id = p_business_id and expires_at > v_now) >= 10 then
      raise exception 'Active upload reservation limit reached' using errcode = '22023';
    end if;
    insert into bp_ingest.upload_intents
      (business_id, source_id, created_by, intent_key, file_name, media_type,
       declared_bytes, client_sha256, created_at, expires_at)
    values (p_business_id,p_source_id,v_actor,p_intent_key,p_file_name,p_media_type,
       p_declared_bytes,p_client_sha256,v_now,v_now + interval '15 minutes')
    returning * into v_row;
  end if;
  return jsonb_build_object(
    'contract_version','1.0', 'upload_id',v_row.id, 'business_id',v_row.business_id,
    'source_id',v_row.source_id, 'intent_key',v_row.intent_key,
    'status',case when v_row.expires_at <= v_now then 'expired' else 'reserved' end,
    'expires_at',v_row.expires_at, 'replayed',v_replay,
    'file_bytes_verified',false, 'processing_enabled',false
  );
end
$function$;
revoke all on function bp_ingest.reserve_upload(uuid,uuid,text,text,bigint,text,uuid)
  from public, anon, authenticated, service_role;
grant execute on function bp_ingest.reserve_upload(uuid,uuid,text,text,bigint,text,uuid)
  to authenticated;

create function public.bp_reserve_upload_intent(
  p_business_id uuid, p_source_id uuid, p_file_name text,
  p_media_type text, p_declared_bytes bigint, p_client_sha256 text,
  p_intent_key uuid
) returns jsonb
language sql security invoker set search_path = ''
as $function$
  select bp_ingest.reserve_upload(p_business_id,p_source_id,p_file_name,
    p_media_type,p_declared_bytes,p_client_sha256,p_intent_key);
$function$;
revoke all on function public.bp_reserve_upload_intent(uuid,uuid,text,text,bigint,text,uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.bp_reserve_upload_intent(uuid,uuid,text,text,bigint,text,uuid)
  to authenticated;
