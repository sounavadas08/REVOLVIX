# JioSaavn playlist search

20 December 2026

All, Online catalog and JioSaavn search request the first 12 playlist matches alongside songs. Playlists searches only JioSaavn playlists. Selecting a card opens the same ordered track view as Home.

- Live controller check on Windows 11 26H2 build 26300.10251 returned 12 playlists and 12 songs for “arijit”. The first playlist, “Arijit Singh - Sad Songs - Hindi”, returned 25 tracks.
- All 53 Flutter tests passed. Fixtures cover playlist-only matches, duplicate and invalid entries, stale responses, failed requests, order and tapping through to the track list at 412 × 905.
- `flutter analyze --no-pub lib test` passed. Repository-wide analysis reported one avoid_print diagnostic in the untracked tool/jiosaavn_fixture_gen.dart at line 20.
- Android debug APK and Windows release builds passed on the Windows host. No on-device playback check or installer packaging was performed.

## Combined personal packages

20 December 2026 on Windows 11 26H2 build 26300.10251. The shared source includes the later Antigravity navigation ripple and mini-player changes. All 53 tests and analysis of lib and test passed together. Both builds used scripts/build-development.ps1 with -PersonalSpotify.

- .final/app-debug.apk passed Android v2 signature verification. The Dart kernel includes both the playlist request and navigation ripple. SHA-256 4C0C2CF329C03A798BE791E1D63C986F72C215037562F3E125F724E39C06AED1
- .final/REVOLVIX-Setup.exe was built with installer/REVOLVIX.nsi. Extracted files matched all 26 expected Windows x64 release files and five MSVC runtime DLLs by SHA-256. Installer SHA-256 A825C6E74D916CD6199C15FFA9DF1D578536406FF9F16332192D1A05F0A58660
- Neither package was installed during this packaging check.

## GitHub development packages

The public build-2026-12-20-playlist-search packages use the same source with the personal Spotify importer disabled. Verified that the configured Spotify Client ID was absent from both application payloads. Android v2 signing and the Windows installer archive integrity check passed. The public packages were not installed.

- app-debug.apk SHA-256 04ec53ecf557f8c7704e0a6ac853f5c7de3a7f1dc681df59f051261f88747cd3
- REVOLVIX-Setup.exe SHA-256 fadae76e9108b59857648d97fe1d1be0b11ed9584abf35c06585aba11797dcd8
