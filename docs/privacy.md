# REVOLVIX privacy

The local player uses the system picker to access selected audio. It stores a managed copy, SHA-256 fingerprint, audio tags and available embedded cover in the app's support directory. SQLite also stores likes, the recent playback cursor for each played track, and effects preferences. The local player performs this workflow without an Internet endpoint or an account.

Original audio files remain under the control of their original storage provider. A managed copy continues to occupy space in the app's support directory. On Android, clearing app storage removes the managed copies and catalog. On Windows, the installer keeps the app's support directory across upgrades and uninstalls. The data lives in the `library` directory returned by the Windows runner's `path_provider` app support location.

Future account-backed sync will send only supported metadata, user-generated library changes, approved mappings and playback state. Device-specific paths, audio bytes and independent provider tokens stay off replication. The [schema notes](../supabase/README.md) document account ownership and deletion constraints. Export, account removal, and remote revocation need end-to-end tests against a configured project before release.
