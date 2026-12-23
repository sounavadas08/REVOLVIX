-- Preserve the original pull shape for installed clients. The new projection
-- shares the same owner lock, change cursor and idempotency receipts.
alter table public.revolvix_devices drop constraint revolvix_devices_platform_check;
alter table public.revolvix_devices add constraint revolvix_devices_platform_check
  check (platform in ('android','windows','web'));

create or replace function public.revolvix_sync_register_device(p_device_id uuid, p_label text, p_platform text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  owner uuid := auth.uid();
  request_session uuid := revolvix_private.sync_session(owner);
  device public.revolvix_devices%rowtype;
  bound_device uuid;
  device_label text := btrim(p_label);
  written_at timestamptz;
begin
  if p_device_id is null or p_device_id = '00000000-0000-0000-0000-000000000000'
     or device_label is null or char_length(device_label) not between 1 and 120
     or p_platform is null or p_platform not in ('android', 'windows', 'web') then
    raise exception using errcode = '22023', message = 'revolvix_invalid_device';
  end if;

  perform revolvix_private.sync_lock(owner);
  select binding.device_id into bound_device
  from revolvix_private.sync_device_sessions as binding
  where binding.session_id = request_session;

  if bound_device is not null then
    perform revolvix_private.sync_require_device(owner, request_session, p_device_id);
  end if;

  select d.* into device
  from public.revolvix_devices as d
  where d.owner_id = owner and d.id = p_device_id;
  written_at := clock_timestamp();

  if device.id is null then
    insert into public.revolvix_devices (id, owner_id, label, platform, registered_at, last_seen_at, updated_at, revision)
    values (p_device_id, owner, device_label, p_platform, written_at, written_at, written_at,
      revolvix_private.sync_next_revision(owner))
    on conflict (id) do nothing;

    if not found then
      raise exception using errcode = '42501', message = 'revolvix_device_unavailable';
    end if;
  elsif device.available and device.platform = 'windows' and p_platform = 'web'
      and device.label = 'Web Browser (REVOLVIX)' then
    update public.revolvix_devices set platform = 'web', updated_at = written_at,
        revision = revolvix_private.sync_next_revision(owner) where id = p_device_id;
  elsif not device.available or device.platform <> p_platform then
    raise exception using errcode = '42501', message = 'revolvix_device_unavailable';
  elsif device.label <> device_label or device.last_seen_at < written_at - interval '1 minute' then
    update public.revolvix_devices
    set label = device_label, last_seen_at = written_at, updated_at = written_at,
        revision = revolvix_private.sync_next_revision(owner)
    where id = p_device_id;
  end if;

  if bound_device is null then
    insert into revolvix_private.sync_device_sessions (session_id, owner_id, device_id)
    values (request_session, owner, p_device_id);
  end if;

  return jsonb_build_object('device_id', p_device_id);
end;
$function$;

create table revolvix_private.portable_changes (
  owner_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('document','favorite')),
  entity_key text not null,
  revision bigint not null,
  data jsonb not null,
  primary key(owner_id,kind,entity_key),
  unique(owner_id,revision)
);
alter table revolvix_private.portable_changes enable row level security;
revoke all on revolvix_private.portable_changes from public, anon, authenticated, service_role;

create function public.revolvix_sync_pull_v2(p_device_id uuid, p_after bigint, p_limit integer default 100)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  owner uuid := auth.uid();
  session_id uuid := revolvix_private.sync_session(owner);
  result jsonb;
begin
  if p_after is null or p_after < 0 or p_limit is null or p_limit not between 1 and 100 then
    raise exception using errcode = '22023', message = 'revolvix_invalid_sync_page';
  end if;

  -- Keep device verification and the page read on the same side of a revoke.
  perform 1
  from revolvix_private.account_revisions as revisions
  where revisions.owner_id = owner
  for share;
  perform revolvix_private.sync_require_device(owner, session_id, p_device_id);

  with page as materialized (
    select c.revision, c.kind, c.data
    from revolvix_private.sync_changes as c
    where c.owner_id = owner and c.revision > p_after
    union all
    select h.revision, 'resume'::text, h.data
    from revolvix_private.listening_history as h
    where h.owner_id = owner and h.revision > p_after
    union all
    select x.revision, x.kind, x.data
    from revolvix_private.portable_changes x
    where x.owner_id = owner and x.revision > p_after
    order by revision
    limit p_limit + 1
  ), returned as (
    select revision, kind, data from page order by revision limit p_limit
  )
  select jsonb_build_object(
    'cursor', coalesce(max(revision), p_after),
    'has_more', (select count(*) > p_limit from page),
    'changes', coalesce(jsonb_agg(to_jsonb(returned) order by revision), '[]'::jsonb)
  )
  into result
  from returned;
  return result;
end;
$function$;

create function public.revolvix_sync_apply_v2(
  p_device_id uuid, p_mutation_id uuid, p_kind text, p_base_revision bigint, p_data jsonb
) returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  owner_ uuid := auth.uid();
  session_ uuid := revolvix_private.sync_session(owner_);
  entity text;
  val jsonb := p_data->'value';
  fingerprint bytea;
  receipt revolvix_private.mutation_receipts%rowtype;
  rev bigint;
  result text;
  item jsonb;
begin
  if p_kind = 'resume' or (p_kind='favorite' and p_data->>'track_key' ~ '^[0-9a-f]{64}$') then
    return public.revolvix_sync_apply(p_device_id,p_mutation_id,p_kind,p_base_revision,p_data);
  end if;
  if p_mutation_id is null or p_base_revision is null or p_base_revision<0
      or jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>524288 then
    raise exception 'Invalid sync mutation' using errcode='22023';
  end if;
  if p_kind='favorite' then
    entity := p_data->>'track_key';
    if entity is null or length(entity)>350 or entity !~ '^(jiosaavn|audius|internetArchive|youtube|itunes|opensubsonic):[A-Za-z0-9_.-]+$'
      or jsonb_typeof(p_data->'liked') is distinct from 'boolean' then
      raise exception 'Invalid favorite' using errcode='22023';
    end if;
  elsif p_kind='document' then
    entity := p_data->>'key';
    if entity is null or length(entity)>357 or val is null or p_data - array['key','value'] <> '{}'::jsonb
       or entity !~ '^(search:[a-f0-9-]{36}|listen:[a-f0-9-]{36}|playlist:[a-zA-Z0-9_.:-]{1,150}|queue|lyrics:[a-zA-Z0-9_.:-]+|pref:(theme|reduce-motion|blur-lyrics|live-background|glass-quality|song-radio|effects))$' then
      raise exception 'Invalid document' using errcode='22023';
    end if;
    if val <> 'null'::jsonb then
      if entity like 'search:%' then
        if jsonb_typeof(val->'term') is distinct from 'string' or length(val->>'term') not between 1 and 250
            or val - array['term','at'] <> '{}'::jsonb then raise exception 'Invalid search' using errcode='22023'; end if;
      elsif entity like 'playlist:%' or entity='queue' then
        if jsonb_typeof(val->'tracks') is distinct from 'array' or jsonb_array_length(val->'tracks') > 1000
          or val - array['name','tracks','index','position_ms','description'] <> '{}'::jsonb
          or (entity like 'playlist:%' and jsonb_typeof(val->'name') is distinct from 'string') then
          raise exception 'Invalid collection' using errcode='22023';
        end if;
      elsif entity like 'pref:%' then
        if jsonb_typeof(val)<>'string' or val#>>'{}' not in ('on','off','light','dark','balanced','ultra','performance') then
          raise exception 'Invalid preference' using errcode='22023';
        end if;
      elsif entity like 'lyrics:%' and (jsonb_typeof(val)<>'string' or length(val#>>'{}') > 65000) then
        raise exception 'Invalid lyric' using errcode='22023';
      end if;
    end if;
  else
    raise exception 'Invalid kind' using errcode='22023';
  end if;
  if entity like 'search:%' or entity like 'listen:%' then
    if val <> 'null'::jsonb and (jsonb_typeof(val->'at') is distinct from 'number' or val->>'at' !~ '^[0-9]{1,14}$') then
      raise exception 'Invalid event timestamp' using errcode='22023';
    end if;
  end if;
  -- Only portable descriptors are stored. Never accept file paths or stream URLs.
  for item in select * from jsonb_array_elements(case
    when p_kind='favorite' then jsonb_build_array(p_data - 'liked')
    when val='null'::jsonb then '[]'::jsonb
    when entity like 'listen:%' then jsonb_build_array(val - 'at' - 'removed')
    when entity='queue' or entity like 'playlist:%' then val->'tracks'
    else '[]'::jsonb end)
  loop
    if jsonb_typeof(item->'track_key') is distinct from 'string'
       or length(item->>'track_key')>350 or item->>'track_key' !~ '^([a-f0-9]{64}|(jiosaavn|audius|internetArchive|youtube|itunes|opensubsonic):[A-Za-z0-9_.-]+)$'
       or jsonb_typeof(item->'title') is distinct from 'string' or length(item->>'title') not between 1 and 512
       or coalesce(jsonb_typeof(item->'artist'),'string') <> 'string'
       or coalesce(jsonb_typeof(item->'album'),'string') <> 'string'
       or (item->>'duration_ms' is not null and (jsonb_typeof(item->'duration_ms') <> 'number' or item->>'duration_ms' !~ '^[0-9]{1,10}$'))
       or (item ? 'cover' and (jsonb_typeof(item->'cover') <> 'string' or item->>'cover' !~ '^https://[a-zA-Z0-9.-]+[.]saavncdn[.]com/[^?#]+$'))
       or item - array['track_key','title','artist','album','cover','duration_ms'] <> '{}'::jsonb then
      raise exception 'Invalid portable track' using errcode='22023';
    end if;
  end loop;
  perform revolvix_private.sync_lock(owner_);
  perform revolvix_private.sync_require_device(owner_,session_,p_device_id);
  fingerprint := sha256(convert_to(jsonb_build_array(p_kind,p_base_revision,p_data)::text,'UTF8'));
  select * into receipt from revolvix_private.mutation_receipts
    where owner_id=owner_ and mutation_id=p_mutation_id;
  if found then
    if receipt.device_id<>p_device_id or receipt.request_fingerprint<>fingerprint then
      raise exception 'Invalid retry' using errcode='22023';
    end if;
    return jsonb_strip_nulls(jsonb_build_object('status',receipt.result_code,'revision',receipt.applied_revision));
  end if;
  select revision into rev from revolvix_private.portable_changes
    where owner_id=owner_ and kind=p_kind and entity_key=entity;
  if coalesce(rev,0) <> p_base_revision then
    result := 'conflict';
    rev := null;
  else
    result := 'applied';
    rev := revolvix_private.sync_next_revision(owner_);
    insert into revolvix_private.portable_changes values
      (owner_,p_kind,entity,rev,p_data || jsonb_build_object('updated_at',clock_timestamp(),'device_id',p_device_id))
      on conflict (owner_id,kind,entity_key) do update set revision=excluded.revision,data=excluded.data;
  end if;
  insert into revolvix_private.mutation_receipts(owner_id,mutation_id,device_id,request_fingerprint,result_code,applied_revision)
    values(owner_,p_mutation_id,p_device_id,fingerprint,result,rev);
  return jsonb_strip_nulls(jsonb_build_object('status',result,'revision',rev));
end;
$$;

revoke all on function public.revolvix_sync_pull_v2(uuid,bigint,integer),
  public.revolvix_sync_apply_v2(uuid,uuid,text,bigint,jsonb) from public,anon,service_role;
grant execute on function public.revolvix_sync_pull_v2(uuid,bigint,integer),
  public.revolvix_sync_apply_v2(uuid,uuid,text,bigint,jsonb) to authenticated;
