# REVOLVIX cloud schema

The [baseline migration](migrations/202612130001_library_schema.sql) assumes a Supabase database with `auth.users`, `auth.uid()` and the standard API roles. It creates owner-only reads for account data and keeps backend revision counters and mutation receipts in a private schema. Account singleton IDs equal the Supabase user ID. Other account rows use client-generated UUIDs for stable offline identity. Track favorites represent liked songs. Statistics can be derived from independent REVOLVIX listening events.

The [online sync migration](migrations/202612130002_online_sync.sql) adds device registration, favorite and resume mutations, paged incremental reads, and device unlinking. It binds devices to a Supabase session, assigns revisions and server timestamps in owner-scoped transactions, and records idempotent mutation receipts. Unlinking blocks the device's library sync and clears any associated playback lease. Supabase account-wide session revocation is a separate operation.

The [listening history migration](migrations/202612150001_listening_history.sql) preserves per-track listening history across track switches, extends resume checkpoints to supported catalog track keys, and adds `public.revolvix_delete_my_account()` for self-service account deletion.

Apply the migrations in filename order and configure the email code templates before building with a hosted project. See the [online setup guide](../docs/online-setup.md).

## Verification

The migration and behavioral checks passed in isolated PostgreSQL 17.5 and 19.0 WASM sessions using PGlite 0.4.5 and 0.6.3. The sessions supplied a minimal Supabase role and authentication schema and applied broad default grants before running the migration. They verified owner-filtered reads, blocked unauthenticated reads and direct writes, private receipt access, foreign key ownership and media types, repeated tracks and deferred playlist ordering, lease revocation, queue tombstones, and account deletion cascades. Supabase Auth, the deployed migration, concurrent writes, and replication require verification in the cloud phases.

Run `npm ci --prefix supabase/tests` and `npm test --prefix supabase/tests` for the online migration. The suite verifies cross-account isolation, session binding, duplicate retries, revision conflicts, tombstones, resume markers, lease removal and deletion cascades against isolated PostgreSQL. Production Auth and remote connectivity require a configured project.

Restore the pre-migration snapshot when rolling back a disposable environment. Use a reviewed forward migration and data export for an environment with account data.
