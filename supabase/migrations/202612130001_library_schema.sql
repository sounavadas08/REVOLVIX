create schema revolvix_private;

revoke all on schema revolvix_private from public, anon, authenticated, service_role;

create table public.revolvix_profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text check (char_length(btrim(display_name)) between 1 and 120),
  revision bigint not null check (revision > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.revolvix_devices (
  id uuid primary key,
  owner_id uuid not null references auth.users (id) on delete cascade,
  label text not null check (char_length(btrim(label)) between 1 and 120),
  platform text not null check (platform in ('android', 'windows')),
  registered_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  revoked_at timestamptz,
  available boolean generated always as (revoked_at is null) stored,
  revision bigint not null check (revision > 0),
  updated_at timestamptz not null default now(),
  unique (owner_id, id),
  unique (owner_id, id, available),
  check (last_seen_at >= registered_at),
  check (revoked_at is null or revoked_at >= registered_at)
);

-- Source identity is a digest of an allowed stable identifier and its authority.
-- Media URIs, absolute paths, credentials, and source payloads are device-local.
create table public.revolvix_library_items (
  id uuid primary key,
  owner_id uuid not null references auth.users (id) on delete cascade,
  kind text not null check (kind in ('track', 'album', 'artist', 'episode')),
  source_kind text not null check (source_kind in ('local', 'opensubsonic', 'podcast_rss')),
  source_key text not null check (source_key ~ '^[0-9a-f]{64}$'),
  title text not null check (char_length(btrim(title)) between 1 and 512),
  contributor text check (char_length(contributor) <= 512),
  collection_title text check (char_length(collection_title) <= 512),
  duration_ms integer check (duration_ms is null or (duration_ms >= 0 and kind in ('track', 'episode'))),
  isrc text check (isrc is null or (isrc ~ '^[A-Z]{2}[A-Z0-9]{3}[0-9]{7}$' and kind = 'track')),
  release_year smallint check (release_year between 1000 and 9999),
  revision bigint not null check (revision > 0),
  added_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (owner_id, id, kind),
  unique (owner_id, source_kind, source_key, kind)
);

create table public.revolvix_playlists (
  id uuid primary key,
  owner_id uuid not null references auth.users (id) on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 120),
  description text check (char_length(description) <= 2000),
  position bigint check (position >= 0),
  offline_requested boolean not null default false,
  revision bigint not null check (revision > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (owner_id, id),
  constraint revolvix_playlists_order unique (owner_id, position) deferrable,
  check ((deleted_at is null) = (position is not null))
);

create table public.revolvix_playlist_entries (
  id uuid primary key,
  owner_id uuid not null,
  playlist_id uuid not null,
  item_id uuid not null,
  item_kind text not null check (item_kind in ('track', 'episode')),
  position bigint check (position >= 0),
  revision bigint not null check (revision > 0),
  added_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  foreign key (owner_id, playlist_id)
    references public.revolvix_playlists (owner_id, id) on delete cascade,
  foreign key (owner_id, item_id, item_kind)
    references public.revolvix_library_items (owner_id, id, kind) deferrable initially deferred,
  constraint revolvix_playlist_entries_order unique (owner_id, playlist_id, position) deferrable,
  check ((deleted_at is null) = (position is not null))
);

create index revolvix_playlist_entries_item_idx
  on public.revolvix_playlist_entries (owner_id, item_id, item_kind);

create table public.revolvix_favorites (
  id uuid primary key,
  owner_id uuid not null,
  item_id uuid not null,
  item_kind text not null,
  revision bigint not null check (revision > 0),
  added_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  foreign key (owner_id, item_id, item_kind)
    references public.revolvix_library_items (owner_id, id, kind) on delete cascade,
  unique (owner_id, item_id)
);

create table public.revolvix_listening_events (
  id uuid primary key,
  owner_id uuid not null references auth.users (id) on delete cascade,
  item_id uuid not null,
  item_kind text not null check (item_kind in ('track', 'episode')),
  device_id uuid not null,
  started_at timestamptz not null,
  listened_ms integer not null check (listened_ms > 0),
  recorded_at timestamptz not null default now(),
  revision bigint not null check (revision > 0),
  foreign key (owner_id, item_id, item_kind)
    references public.revolvix_library_items (owner_id, id, kind) deferrable initially deferred,
  foreign key (owner_id, device_id)
    references public.revolvix_devices (owner_id, id) deferrable initially deferred
);

create index revolvix_listening_events_history_idx
  on public.revolvix_listening_events (owner_id, started_at desc, id);

-- Account singleton IDs equal the owning auth user ID.
create table public.revolvix_playback_states (
  id uuid primary key references auth.users (id) on delete cascade,
  current_queue_entry_id uuid,
  last_item_id uuid,
  last_item_kind text check (last_item_kind in ('track', 'episode')),
  position_ms integer not null default 0 check (position_ms >= 0),
  status text not null default 'stopped' check (status in ('stopped', 'paused', 'playing')),
  repeat_mode text not null default 'off' check (repeat_mode in ('off', 'track', 'queue')),
  shuffle_enabled boolean not null default false,
  shuffle_seed integer,
  active_device_id uuid,
  lease_device_available boolean generated always as (true) stored,
  lease_generation bigint not null default 0 check (lease_generation >= 0),
  lease_expires_at timestamptz,
  revision bigint not null check (revision > 0),
  updated_at timestamptz not null default now(),
  foreign key (id, last_item_id, last_item_kind)
    references public.revolvix_library_items (owner_id, id, kind) deferrable initially deferred,
  foreign key (id, active_device_id, lease_device_available)
    references public.revolvix_devices (owner_id, id, available) deferrable initially deferred,
  check ((last_item_id is null) = (last_item_kind is null)),
  check (shuffle_enabled = (shuffle_seed is not null)),
  check ((active_device_id is null) = (lease_expires_at is null)),
  check (active_device_id is null or lease_generation > 0),
  check (status <> 'playing' or (active_device_id is not null and current_queue_entry_id is not null))
);

create table public.revolvix_playback_queue (
  id uuid primary key,
  owner_id uuid not null references public.revolvix_playback_states (id) on delete cascade,
  item_id uuid not null,
  item_kind text not null check (item_kind in ('track', 'episode')),
  position bigint check (position >= 0),
  revision bigint not null check (revision > 0),
  added_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  in_queue boolean generated always as (deleted_at is null) stored,
  foreign key (owner_id, item_id, item_kind)
    references public.revolvix_library_items (owner_id, id, kind) deferrable initially deferred,
  unique (owner_id, id, in_queue),
  constraint revolvix_playback_queue_order unique (owner_id, position) deferrable,
  check ((deleted_at is null) = (position is not null))
);

alter table public.revolvix_playback_states
  add column current_entry_in_queue boolean generated always as (true) stored,
  add constraint revolvix_playback_current_entry_fk
    foreign key (id, current_queue_entry_id, current_entry_in_queue)
    references public.revolvix_playback_queue (owner_id, id, in_queue) deferrable initially deferred;

create table public.revolvix_account_preferences (
  id uuid primary key references auth.users (id) on delete cascade,
  color_scheme text not null default 'system' check (color_scheme in ('system', 'light', 'dark')),
  theme_id text not null default 'revolvix' check (theme_id ~ '^[a-z0-9_-]{1,64}$'),
  motion_preference text not null default 'system' check (motion_preference in ('system', 'reduced')),
  wifi_only_downloads boolean not null default true,
  auto_download_enabled boolean not null default false,
  revision bigint not null check (revision > 0),
  updated_at timestamptz not null default now()
);

create table public.revolvix_download_preferences (
  id uuid primary key,
  owner_id uuid not null,
  item_id uuid not null,
  item_kind text not null check (item_kind in ('track', 'episode')),
  offline_requested boolean not null,
  revision bigint not null check (revision > 0),
  updated_at timestamptz not null default now(),
  foreign key (owner_id, item_id, item_kind)
    references public.revolvix_library_items (owner_id, id, kind) on delete cascade,
  unique (owner_id, item_id)
);

create table public.revolvix_equalizer_presets (
  id uuid primary key,
  owner_id uuid not null references auth.users (id) on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 120),
  band_gains_db numeric(5, 2)[] not null,
  preamp_db numeric(5, 2) not null default 0 check (preamp_db between -24 and 24),
  bass_db numeric(5, 2) not null default 0 check (bass_db between -24 and 24),
  treble_db numeric(5, 2) not null default 0 check (treble_db between -24 and 24),
  revision bigint not null check (revision > 0),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  check (
    array_ndims(band_gains_db) = 1 and array_lower(band_gains_db, 1) = 1
    and cardinality(band_gains_db) = 10
    and coalesce(-24 <= all(band_gains_db) and 24 >= all(band_gains_db), false)
  )
);

create index revolvix_equalizer_presets_owner_idx on public.revolvix_equalizer_presets (owner_id);

create table public.revolvix_verified_track_mappings (
  id uuid primary key,
  owner_id uuid not null,
  source_item_id uuid not null,
  target_item_id uuid not null,
  item_kind text generated always as ('track'::text) stored,
  verified_at timestamptz not null default now(),
  revision bigint not null check (revision > 0),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  foreign key (owner_id, source_item_id, item_kind)
    references public.revolvix_library_items (owner_id, id, kind) on delete cascade,
  foreign key (owner_id, target_item_id, item_kind)
    references public.revolvix_library_items (owner_id, id, kind) on delete cascade,
  unique (owner_id, source_item_id, target_item_id),
  check (source_item_id <> target_item_id)
);

create index revolvix_verified_track_mappings_target_idx
  on public.revolvix_verified_track_mappings (owner_id, target_item_id);

-- The future mutation API increments this row transactionally before writing
-- account replicas. The receipt binds a mutation ID to the device and request.
create table revolvix_private.account_revisions (
  owner_id uuid primary key references auth.users (id) on delete cascade,
  last_revision bigint not null default 0 check (last_revision >= 0)
);

create table revolvix_private.mutation_receipts (
  owner_id uuid not null references auth.users (id) on delete cascade,
  mutation_id uuid not null,
  device_id uuid not null,
  request_fingerprint bytea not null check (octet_length(request_fingerprint) = 32),
  result_code text not null check (result_code ~ '^[a-z][a-z0-9_]{0,63}$'),
  applied_revision bigint check (applied_revision > 0),
  recorded_at timestamptz not null default now(),
  foreign key (owner_id, device_id)
    references public.revolvix_devices (owner_id, id) deferrable initially deferred,
  primary key (owner_id, mutation_id),
  unique (owner_id, applied_revision)
);

alter table revolvix_private.account_revisions enable row level security;
alter table revolvix_private.mutation_receipts enable row level security;

revoke all on all tables in schema revolvix_private from public, anon, authenticated, service_role;

-- Keep direct API access read-only even on projects with broad default grants.
do $policies$
declare
  relation record;
begin
  for relation in
    select * from (values
      ('revolvix_profiles', 'id'),
      ('revolvix_devices', 'owner_id'),
      ('revolvix_library_items', 'owner_id'),
      ('revolvix_playlists', 'owner_id'),
      ('revolvix_playlist_entries', 'owner_id'),
      ('revolvix_favorites', 'owner_id'),
      ('revolvix_listening_events', 'owner_id'),
      ('revolvix_playback_states', 'id'),
      ('revolvix_playback_queue', 'owner_id'),
      ('revolvix_account_preferences', 'id'),
      ('revolvix_download_preferences', 'owner_id'),
      ('revolvix_equalizer_presets', 'owner_id'),
      ('revolvix_verified_track_mappings', 'owner_id')
    ) as owned(table_name, owner_column)
  loop
    execute format('alter table public.%I enable row level security', relation.table_name);
    execute format(
      'revoke all on table public.%I from public, anon, authenticated, service_role', relation.table_name
    );
    execute format('grant select on table public.%I to authenticated', relation.table_name);
    execute format(
      'create policy select_owned on public.%I for select to authenticated using ((select auth.uid()) = %I)',
      relation.table_name, relation.owner_column
    );
  end loop;
end;
$policies$;
