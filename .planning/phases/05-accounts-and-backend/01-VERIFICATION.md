# Online milestone verification

- The account and library-sync build compiled for Windows and Android. A native Android API 35 fixture opened the sign-in, registration and recovery UI.
- Isolated PostgreSQL checks covered owner and session isolation, idempotency, conflict rejection, resume markers, device revocation and deletion cascades.
- Flutter tests covered local playback-library behavior, persisted offline edits, retry after a lost response, account switching, stale-write conflicts, remote resume metadata and relink recovery.
- Hosted Supabase sign-in, email delivery and Windows-to-Android sync require a staging project. See the [online setup guide](../../../docs/online-setup.md).
- Online provider changes require separate native and provider-policy verification before release.
