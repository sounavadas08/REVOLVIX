# Song Radio and connected playback

20 December 2026, Windows 11 x64 build 26300.10251.

## Listening

- [Spotify Radio](https://support.spotify.com/us/article/spotify-radio/) describes a changing selection based on a song, artist or album. REVOLVIX implements the song-based flow using its own library and JioSaavn. In Now Playing, open Track options and choose Start Song Radio. This replaces the queue. The autoplay switch controls continuation after the final song with repeat off.
- Local radio shuffles available songs by genre, falling back to artist when genre tags are missing. New imports retain genre tags. Earlier imports may lack tags. JioSaavn songs use its related-track station. Recently queued IDs and the current song are excluded. A pending mix is discarded on a newer playback request or profile change.
- Home supports pull to refresh, a visible refresh action and periodic refresh when active. A failed refresh keeps the last usable shelves. System Back returns from a main tab or filtered Home to the main Home view before exit. Sheets and the full player retain their own dismissal.
- History cards include covers where available, artist and replay controls. Account history shows the resume point. Guest JioSaavn history stores up to 30 entries locally without media URLs.
- Library accepts full Spotify playlist URLs. Anyone can save a link. Personal builds can transfer the signed-in owner's playlists through Spotify authorization, then save ordered JioSaavn matches and a skipped count. See [provider notes](../../../docs/provider-policy.md) and [Spotify Developer Policy](https://developer.spotify.com/business/documentation/policy).

## Device controls

Sign in to the same REVOLVIX account on Android and Windows. Load music on one device and use Control another device in the other device's header. Play, pause, previous or restart, and next operate on the target queue. The app must be running with network access. Audio stays on the target device.

The private status table holds one current track per registered device. A verified session publishes title, artist, playback status, next availability and a random track instance. It polls every three seconds while a track is loaded. The controls list refreshes every two seconds. Devices disappear after 15 seconds without contact and commands expire after ten seconds. Server checks cover the account, registered device session, revocation and track instance.

## Evidence

- Live JioSaavn search for “tum hi ho” returned a seed with 15 station songs. Three requested covers loaded, Home returned shelves and the first station song resolved to a playable source.
- Applied the [migration](../../../supabase/migrations/202612200003_remote_playback.sql) on the configured Supabase project. The [rollback test](../05-accounts-and-backend/03-REMOTE-SMOKE.sql) verified Windows discovery of an Android player, single delivery of pause, rejection of an old track instance, expiration, revocation and cross-account isolation.
- Live two-device playback, physical Android gestures, and an authorized Spotify transfer have not been exercised. No physical device was modified.

## Local packages

The final run passed 62 Flutter tests after concurrent Home and motion updates. Analysis of lib and test passed. Repository-wide analysis also reported an existing avoid_print diagnostic in the untracked fixture generator. The application and shader hashes were stable across the final build and test run.

- Android debug APK signature verified. `.final/app-debug.apk` SHA-256 E6B87A0A23ED95DB319E361194E7BEBD9CDB21EEDB1F48C19A92737A8FFDCCDC
- Windows x64 NSIS release checked by extraction and comparison of 26 payload files and five runtime libraries. `.final/REVOLVIX-Setup.exe` SHA-256 98FD607703B2BDA5B15ED79C4F293A2D28A61B2BDCA7249D7B1FDDE5B802613B

Both local builds use the personal configuration. No GitHub release was made.

## Combined Home patch

20 December 2026 on Windows 11 x64 build 26300.10251. Antigravity's latest Home, graphics tiers, transitions and shader fallback changes were present. The patch prevents an empty signed-in history from falling back to guest songs on Jump back in and constrains long desktop navigation labels. The guest-to-account widget test and all 63 personal-mode Flutter tests passed. Analysis of lib and test passed. The repository-wide check reported avoid_print in the untracked fixture generator.

Both builds used the same application files, shaders and assets, verified by hash. Android signature and ZIP integrity passed. The extracted NSIS payload matched all 26 expected release files and five runtime DLLs. No physical device or installed copy was changed.

- .final/app-debug.apk SHA-256 f30e0295e08aa061a68606fb809713db79d71c9eeba4655a195c574d49158d4a
- .final/REVOLVIX-Setup.exe SHA-256 1474fe2d6b2d194ce4e4b6b00fcbc7aa90fdf2043a44ae32915116912a449213

## Public development build

The build-2026-12-20-radio-devices release uses the same sources with personal Spotify transfer disabled. All 63 tests passed in this configuration. The Android signature, ZIP integrity, Windows payload and absence of the personal Spotify Client ID were verified.

- app-debug.apk SHA-256 396ad536739ef110fc306ed26d47a88a343524d2a4e294938a604dfa4c20ea8b
- REVOLVIX-Setup.exe SHA-256 1ca14bf0043bdf726ee987b04cc3c907b0e9320efb180b6b35390c98dce079d7
