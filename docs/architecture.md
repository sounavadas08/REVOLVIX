# REVOLVIX architecture

## Functional boundaries

| Boundary | Ownership |
| --- | --- |
| Presentation | Flutter app shell, responsive navigation, design system, feature views, accessibility and routing |
| Local library | User-selected audio, managed file storage, SQLite index, metadata, search, favorites and history |
| Playback | A unified controller over one platform player, provider resolution, explicit capabilities, position and transport |
| Provider connectors | Isolate Spotify, OpenSubsonic, Audius, Internet Archive, iTunes previews, MusicBrainz, lyrics, search, podcasts and downloads by provider. Reuse common recording identity and matching (`lib/features/providers/`) where permitted |
| Accounts | Supabase Auth and backend-account lifecycle. Spotify OAuth is an independent connection |
| Sync | Account-scoped SQLite projection, validated Supabase mutations, persistent outbox and linked devices. PowerSync and active playback transfer remain planned |

Provider interfaces have separate jobs. Metadata and search yield metadata records. Playlist adapters perform authorized library mutations. Resolvers return a playable source or a reason it is unavailable. Only playback adapters receive an authorized playable URI. Downloads require their own permission check. Lyrics and podcasts retain origin and attribution. Local paths, credentials and protected media never enter cloud sync.

## Native audio and storage

Use `just_audio` 0.10.6 for a single queue abstraction and its Android Media3 implementation. Use `just_audio_windows` 0.2.4 for the WinRT MediaPlayer adapter. That published release supports playlist, seek, speed, volume and repeat/shuffle. Windows codecs and gapless transitions depend on the OS and require separate validation. `audio_service` and `audio_session` are the candidates for Android system integration. `smtc_windows` is a fallback if WinRT auto transport needs replacement. The separate `media_kit` and `just_audio_media_kit` engines were evaluated and deferred pending a portable DSP requirement and binary-license review. [just_audio](https://pub.dev/packages/just_audio) · [Windows adapter](https://pub.dev/packages/just_audio_windows) · [media_kit](https://pub.dev/packages/media_kit) · [Media Kit bridge](https://pub.dev/packages/just_audio_media_kit) · [audio_service](https://pub.dev/packages/audio_service) · [audio_session](https://pub.dev/packages/audio_session) · [Windows SMTC](https://pub.dev/packages/smtc_windows)

Use the Flutter team’s `file_selector` and `path_provider` for native selection and app-owned paths, `sqlite3` for the local catalog, `crypto` for SHA-256 content identity and `audio_metadata_reader` for user-file tags. Retain source filename as fallback. Stream file reads, promote completed files by same-directory rename and keep managed paths relative to the storage root. Build resolution and platform verification are recorded alongside the lockfile. [Flutter file selector](https://pub.dev/packages/file_selector) · [Platform paths](https://pub.dev/packages/path_provider) · [SQLite binding](https://pub.dev/packages/sqlite3) · [Hashing](https://pub.dev/packages/crypto) · [Tag reader](https://pub.dev/packages/audio_metadata_reader)

Use Flutter navigation and scoped state for the initial native destinations. Flutter 3.50 moves its Material widgets to `material_ui`. REVOLVIX uses that package for semantic controls and builds its own presentation surfaces. Revisit GoRouter and Riverpod when account guards, deep links and multiple asynchronous feature stores are introduced. [Material UI](https://pub.dev/packages/material_ui)

## Account and replication model

Local SQLite is authoritative for device-only media, paths and preferences. Cloud PostgreSQL is authoritative for account data. The [initial migration](../supabase/migrations/202612130001_library_schema.sql) provisions account-scoped tables, constraints, and RLS. The [online migration](../supabase/migrations/202612130002_online_sync.sql) provides device registration, favorite and paused-resume mutations, and incremental reads. The [listening history migration](../supabase/migrations/202612150001_listening_history.sql) adds per-track listening history retention and `public.revolvix_delete_my_account()`.

Each installation and mutation has a stable UUID. The outbox provides the optimistic account view and preserves operations across restarts. The server authenticates the owner and Supabase session, validates fields and obtains an owner-scoped transaction lock before allocating a revision. Mutation receipts deduplicate retries. SQLite reconciles paged revisions and tombstones through the sync RPCs. The client rejects stale writes and retrieves the newer account state.

Use independent stable playlist positions and server revisions. Rebase moves against current neighboring items and atomically rebalance when positions run out. Preserve conflicts on playlist metadata for review. Use append-only, UUID-keyed listening events for statistics. Per-account and per-device settings carry separate scopes.

Store handoff as one playback state per user. A transaction validates the lease generation, revocation state and account ownership before moving a lease to an eligible device. Receiving devices estimate a current position only while the timestamp is recent and playback was running. Stage resolution of the receiving queue and report unavailable tracks before transfer. Never expect byte-identical audio or files on both devices.

## Security and privacy

Use OS credential stores and short-lived tokens. Bind OAuth callbacks to the initiating request and keep secret material in server-side configuration. Suppress sensitive paths, signed URLs, credentials and provider payloads in logs. Import app-managed copies after explicit file selection. Add full verification of deletion, export, revocation, origin rights and per-owner RLS before enabling supervised cloud tests.
