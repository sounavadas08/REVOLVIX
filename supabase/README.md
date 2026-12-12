# REVOLVIX cloud schema

The [baseline migration](migrations/202612130001_library_schema.sql) assumes a Supabase database with `auth.users`, `auth.uid()` and the standard API roles. It creates owner-only reads for account data and keeps backend revision counters and mutation receipts in a private schema. Account singleton IDs equal the Supabase user ID. Other account rows use client-generated UUIDs for stable offline identity. Track favorites represent liked songs. Statistics can be derived from independent REVOLVIX listening events.

The future mutation API will assign revisions and server timestamps, enforce current-device authorization, and commit receipts with validated writes. Revocation must clear the associated lease in the same transaction. Session revocation and PowerSync download authorization also require backend configuration. Configure a publication of approved tables and owner-filtered sync streams before exposing replication. Keep the generated columns used by relational checks out of the replication projection.

## Verification

The migration and behavioral checks passed in isolated PostgreSQL 17.5 and 19.0 WASM sessions using PGlite 0.4.5 and 0.6.3. The sessions supplied a minimal Supabase role and authentication schema and applied broad default grants before running the migration. They verified owner-filtered reads, blocked unauthenticated reads and direct writes, private receipt access, foreign key ownership and media types, repeated tracks and deferred playlist ordering, lease revocation, queue tombstones, and account deletion cascades. Supabase Auth, the deployed migration, concurrent writes, and replication require verification in the cloud phases.

Restore the pre-migration snapshot when rolling back a disposable environment. Use a reviewed forward migration and data export for an environment with account data.
