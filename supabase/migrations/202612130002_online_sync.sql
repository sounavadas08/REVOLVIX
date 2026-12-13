-- This projection retains one revision per favorite and one resume marker
-- per account. It is independent of playback queues and active-device leases.
create table revolvix_private.sync_changes (
  owner_id uuid not null references auth.users (id) on delete cascade,
  kind text not null check (kind in ('favorite', 'resume')),
  entity_key text not null,
  revision bigint not null check (revision > 0),
  data jsonb not null check (jsonb_typeof(data) = 'object'),
  primary key (owner_id, kind, entity_key),
  unique (owner_id, revision),
  check (
    (kind = 'favorite' and entity_key ~ '^[0-9a-f]{64}$')
    or (kind = 'resume' and entity_key = '')
  )
);

create table revolvix_private.sync_device_sessions (
  session_id uuid primary key references auth.sessions (id) on delete cascade,
  owner_id uuid not null,
  device_id uuid not null,
  foreign key (owner_id, device_id)
    references public.revolvix_devices (owner_id, id) on delete cascade
);

create index sync_device_sessions_device_idx
  on revolvix_private.sync_device_sessions (owner_id, device_id);

alter table revolvix_private.sync_changes enable row level security;
alter table revolvix_private.sync_device_sessions enable row level security;
revoke all on table revolvix_private.sync_changes, revolvix_private.sync_device_sessions
  from public, anon, authenticated, service_role;

create function revolvix_private.sync_session(p_owner uuid)
returns uuid
language plpgsql
set search_path = ''
as $function$
declare
  claims jsonb := auth.jwt();
  request_session uuid := (claims ->> 'session_id')::uuid;
begin
  if p_owner is null or request_session is null
     or claims ->> 'is_anonymous' = 'true'
     or not exists (
       select 1 from auth.sessions as sessions
       where sessions.id = request_session and sessions.user_id = p_owner
     ) then
    raise exception using errcode = '28000', message = 'revolvix_sign_in_required';
  end if;
  return request_session;
end;
$function$;

create function revolvix_private.sync_lock(p_owner uuid)
returns void
language plpgsql
set search_path = ''
as $function$
begin
  insert into revolvix_private.account_revisions (owner_id)
  values (p_owner)
  on conflict (owner_id) do nothing;

  perform 1
  from revolvix_private.account_revisions as revisions
  where revisions.owner_id = p_owner
  for update;
end;
$function$;

-- Callers allocate revisions while holding the owner row lock.
create function revolvix_private.sync_next_revision(p_owner uuid)
returns bigint
language sql
set search_path = ''
as $function$
  update revolvix_private.account_revisions
  set last_revision = last_revision + 1
  where owner_id = p_owner
  returning last_revision;
$function$;

create function revolvix_private.sync_require_device(p_owner uuid, p_session uuid, p_device uuid)
returns void
language plpgsql
set search_path = ''
as $function$
begin
  if not exists (
    select 1
    from revolvix_private.sync_device_sessions as binding
    join public.revolvix_devices as device
      on device.owner_id = binding.owner_id and device.id = binding.device_id
    where binding.session_id = p_session
      and binding.owner_id = p_owner
      and binding.device_id = p_device
      and device.available
  ) then
    raise exception using errcode = '42501', message = 'revolvix_device_unavailable';
  end if;
end;
$function$;

revoke all on function revolvix_private.sync_session(uuid),
  revolvix_private.sync_lock(uuid), revolvix_private.sync_next_revision(uuid),
  revolvix_private.sync_require_device(uuid, uuid, uuid)
  from public, anon, authenticated, service_role;

create function public.revolvix_sync_register_device(p_device_id uuid, p_label text, p_platform text)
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
     or p_platform is null or p_platform not in ('android', 'windows') then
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

create function public.revolvix_sync_pull(p_device_id uuid, p_after bigint, p_limit integer default 100)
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
    order by c.revision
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

create function public.revolvix_sync_apply(
  p_device_id uuid, p_mutation_id uuid, p_kind text, p_base_revision bigint, p_data jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
set timezone = 'UTC'
as $function$
declare
  owner uuid := auth.uid();
  session_id uuid := revolvix_private.sync_session(owner);
  fingerprint bytea;
  receipt revolvix_private.mutation_receipts%rowtype;
  track_key text := p_data ->> 'track_key';
  title text := btrim(p_data ->> 'title');
  artist text := coalesce(p_data ->> 'artist', '');
  album text := coalesce(p_data ->> 'album', '');
  duration_ms integer;
  position_ms integer;
  liked boolean;
  change_key text;
  item uuid;
  current_revision bigint;
  applied_revision bigint;
  written_at timestamptz;
  change_data jsonb;
begin
  if p_mutation_id is null or p_base_revision is null or p_base_revision < 0
     or p_kind is null or p_kind not in ('favorite', 'resume')
     or jsonb_typeof(p_data) is distinct from 'object'
     or octet_length(p_data::text) > 8192 then
    raise exception using errcode = '22023', message = 'revolvix_invalid_mutation';
  end if;

  if coalesce(jsonb_typeof(p_data -> 'artist'), 'null') not in ('string', 'null')
     or coalesce(jsonb_typeof(p_data -> 'album'), 'null') not in ('string', 'null')
     or jsonb_typeof(p_data -> 'track_key') is distinct from 'string'
     or jsonb_typeof(p_data -> 'title') is distinct from 'string'
     or track_key !~ '^[0-9a-f]{64}$'
     or char_length(title) not between 1 and 512
     or char_length(artist) > 512 or char_length(album) > 512 then
    raise exception using errcode = '22023', message = 'revolvix_invalid_track';
  end if;

  if p_data ->> 'duration_ms' is not null then
    if jsonb_typeof(p_data -> 'duration_ms') is distinct from 'number'
       or (p_data ->> 'duration_ms') !~ '^[0-9]{1,10}$' then
      raise exception using errcode = '22023', message = 'revolvix_invalid_duration';
    end if;
    if (p_data ->> 'duration_ms')::bigint > 2147483647 then
      raise exception using errcode = '22023', message = 'revolvix_invalid_duration';
    end if;
    duration_ms := (p_data ->> 'duration_ms')::integer;
  end if;

  if p_kind = 'favorite' then
    if jsonb_typeof(p_data -> 'liked') is distinct from 'boolean'
       or p_data - array['track_key', 'title', 'artist', 'album', 'duration_ms', 'liked'] <> '{}'::jsonb then
      raise exception using errcode = '22023', message = 'revolvix_invalid_favorite';
    end if;
    liked := (p_data ->> 'liked')::boolean;
    change_key := track_key;
  else
    if jsonb_typeof(p_data -> 'position_ms') is distinct from 'number'
       or (p_data ->> 'position_ms') !~ '^[0-9]{1,10}$'
       or p_data - array['track_key', 'title', 'artist', 'album', 'duration_ms', 'position_ms'] <> '{}'::jsonb then
      raise exception using errcode = '22023', message = 'revolvix_invalid_resume';
    end if;
    if (p_data ->> 'position_ms')::bigint > 2147483647 then
      raise exception using errcode = '22023', message = 'revolvix_invalid_resume';
    end if;
    position_ms := (p_data ->> 'position_ms')::integer;
    change_key := '';
  end if;

  perform revolvix_private.sync_lock(owner);
  perform revolvix_private.sync_require_device(owner, session_id, p_device_id);
  fingerprint := sha256(convert_to(jsonb_build_array(p_kind, p_base_revision, p_data)::text, 'UTF8'));

  select r.* into receipt
  from revolvix_private.mutation_receipts as r
  where r.owner_id = owner and r.mutation_id = p_mutation_id;

  if found then
    if receipt.device_id <> p_device_id or receipt.request_fingerprint <> fingerprint then
      raise exception using errcode = '22023', message = 'revolvix_mutation_id_reused';
    end if;
    return jsonb_strip_nulls(jsonb_build_object(
      'status', receipt.result_code, 'revision', receipt.applied_revision
    ));
  end if;

  select c.revision into current_revision
  from revolvix_private.sync_changes as c
  where c.owner_id = owner and c.kind = p_kind and c.entity_key = change_key;

  if coalesce(current_revision, 0) <> p_base_revision then
    insert into revolvix_private.mutation_receipts (owner_id, mutation_id, device_id, request_fingerprint, result_code)
    values (owner, p_mutation_id, p_device_id, fingerprint, 'conflict');
    return jsonb_build_object('status', 'conflict');
  end if;

  applied_revision := revolvix_private.sync_next_revision(owner);
  written_at := clock_timestamp();
  change_data := jsonb_build_object(
    'track_key', track_key, 'title', title, 'artist', artist, 'album', album,
    'duration_ms', duration_ms, 'updated_at', written_at
  );

  if p_kind = 'favorite' then
    insert into public.revolvix_library_items (
      id, owner_id, kind, source_kind, source_key, title, contributor, collection_title, duration_ms, revision, updated_at
    ) values (gen_random_uuid(), owner, 'track', 'local', track_key, title, artist, album,
      duration_ms, applied_revision, written_at)
    on conflict (owner_id, source_kind, source_key, kind) do update
    set title = excluded.title, contributor = excluded.contributor,
        collection_title = excluded.collection_title, duration_ms = excluded.duration_ms,
        revision = excluded.revision, updated_at = excluded.updated_at, deleted_at = null
    returning id into item;

    insert into public.revolvix_favorites (id, owner_id, item_id, item_kind, revision, updated_at, deleted_at)
    values (gen_random_uuid(), owner, item, 'track', applied_revision, written_at,
      case when not liked then written_at end)
    on conflict (owner_id, item_id) do update
    set revision = excluded.revision, updated_at = excluded.updated_at, deleted_at = excluded.deleted_at;

    change_data := change_data || jsonb_build_object('liked', liked);
  else
    change_data := change_data || jsonb_build_object('position_ms', position_ms, 'device_id', p_device_id);
  end if;

  insert into revolvix_private.sync_changes (owner_id, kind, entity_key, revision, data)
  values (owner, p_kind, change_key, applied_revision, change_data)
  on conflict on constraint sync_changes_pkey do update
  set revision = excluded.revision, data = excluded.data;

  insert into revolvix_private.mutation_receipts (
    owner_id, mutation_id, device_id, request_fingerprint, result_code, applied_revision
  ) values (owner, p_mutation_id, p_device_id, fingerprint, 'applied', applied_revision);

  return jsonb_build_object('status', 'applied', 'revision', applied_revision);
end;
$function$;

create function public.revolvix_sync_revoke_device(p_device_id uuid, p_target_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  owner uuid := auth.uid();
  session_id uuid := revolvix_private.sync_session(owner);
  target public.revolvix_devices%rowtype;
  applied_revision bigint;
  written_at timestamptz;
begin
  if p_target_id is null or p_target_id = p_device_id then
    raise exception using errcode = '22023', message = 'revolvix_invalid_revocation_target';
  end if;

  perform revolvix_private.sync_lock(owner);
  perform revolvix_private.sync_require_device(owner, session_id, p_device_id);
  select d.* into target from public.revolvix_devices as d
  where d.owner_id = owner and d.id = p_target_id;

  if target.id is null then
    raise exception using errcode = '42501', message = 'revolvix_device_unavailable';
  end if;

  if target.available then
    applied_revision := revolvix_private.sync_next_revision(owner);
    written_at := clock_timestamp();

    update public.revolvix_playback_states
    set active_device_id = null, lease_expires_at = null,
        lease_generation = lease_generation + 1,
        status = case when status = 'playing' then 'paused' else status end,
        revision = applied_revision, updated_at = written_at
    where id = owner and active_device_id = p_target_id;

    update public.revolvix_devices
    set revoked_at = written_at, updated_at = written_at, revision = applied_revision
    where id = p_target_id;
  end if;

  return jsonb_build_object('device_id', p_target_id);
end;
$function$;

revoke all on function public.revolvix_sync_register_device(uuid, text, text),
  public.revolvix_sync_pull(uuid, bigint, integer),
  public.revolvix_sync_apply(uuid, uuid, text, bigint, jsonb),
  public.revolvix_sync_revoke_device(uuid, uuid)
  from public, anon, authenticated, service_role;

grant execute on function public.revolvix_sync_register_device(uuid, text, text),
  public.revolvix_sync_pull(uuid, bigint, integer),
  public.revolvix_sync_apply(uuid, uuid, text, bigint, jsonb),
  public.revolvix_sync_revoke_device(uuid, uuid)
  to authenticated;
