# REVOLVIX privacy

The local player uses the system picker to access selected audio. It stores a managed copy, SHA-256 fingerprint, audio tags and available embedded cover in the app's support directory. SQLite also stores likes, the recent playback cursor for each played track, and effects preferences. The local player performs this workflow without an Internet endpoint or an account.

Original audio files remain under the control of their original storage provider. A managed copy continues to occupy space in the app's support directory. On Android, clearing app storage removes the managed copies and catalog. On Windows, the installer keeps the app's support directory across upgrades and uninstalls. The data lives in the `library` directory returned by the Windows runner's `path_provider` app support location.

When a configured account is signed in, REVOLVIX sends the SHA-256 identifier, title, artist, album and duration of a liked track or paused recording. Sync also stores the liked state, resume position, device ID and last-seen time. Audio, artwork bytes and filesystem paths remain on the device. The app uses the operating system's secure store for its Supabase session.

Cached changes and waiting edits are scoped to the backend and account on the device. Signing out ends the local session and hides that account's cache. Its waiting edits can resume if the same user signs back in. Unlinking stops sync for that device. Linking again after revocation requires a fresh sign-in and confirmation before discarding its previous pending edits. The [schema notes](../supabase/README.md) document account ownership and deletion constraints. Account export and self-service removal are pending.
