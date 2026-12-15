-- Retain each track's most recent checkpoint. The latest checkpoint remains in
-- sync_changes so older clients can keep using the same resume RPC contract.
create table revolvix_private.listening_history (
  owner_id uuid not null references auth.users(id) on delete cascade,
  track_key text not null,
  revision bigint not null,
  data jsonb not null,
  primary key(owner_id, track_key),
  unique(owner_id, revision)
);
alter table revolvix_private.listening_history enable row level security;
revoke all on revolvix_private.listening_history from public, anon, authenticated, service_role;

create function revolvix_private.archive_previous_track() returns trigger
language plpgsql set search_path = '' as $$
begin
  delete from revolvix_private.listening_history
    where owner_id = new.owner_id and track_key = new.data->>'track_key';
  insert into revolvix_private.listening_history values
    (old.owner_id, old.data->>'track_key', old.revision, old.data)
  on conflict (owner_id, track_key) do update
    set revision = excluded.revision, data = excluded.data;
  return new;
end;
$$;

create trigger save_previous_track after update on revolvix_private.sync_changes
for each row when (old.kind = 'resume' and old.data->>'track_key' <> new.data->>'track_key')
execute function revolvix_private.archive_previous_track();

create or replace function public.revolvix_sync_pull(p_device_id uuid, p_after bigint, p_limit integer default 100)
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

create or replace function public.revolvix_sync_apply(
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
     or (track_key !~ '^[0-9a-f]{64}$' and
         (p_kind <> 'resume' or char_length(track_key) > 350 or track_key !~ '^(youtube|audius|internetArchive|itunes|opensubsonic):[A-Za-z0-9_.-]+$'))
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


create function public.revolvix_delete_my_account() returns void
language plpgsql security definer set search_path = '' as $$
declare
  owner uuid := auth.uid();
begin
  perform revolvix_private.sync_session(owner);
  delete from auth.users where id = owner;
end;
$$;
revoke all on function public.revolvix_delete_my_account() from public, anon, service_role;
grant execute on function public.revolvix_delete_my_account() to authenticated;
