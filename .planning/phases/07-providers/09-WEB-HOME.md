# Web Home verification

23 December 2026 · Windows 11 Pro 10.0.26300 · Chrome 159.0.8154.110 · Node 24.20.0

Home uses the same JioSaavn launch, album and playlist endpoints as Android, with up to 12 cards per shelf. The launch feed is public and cached in memory for five minutes. Refresh requests a new feed. Song Radio for a JioSaavn song starts a station for that song and falls back to an artist search if needed.

Removed the default catalog, audio, artwork, reset control and preloaded playback queue. On loading a browser profile or JSON backup, the app removes the twelve known sample IDs and filters six seeded playlists. A seeded playlist containing user-added tracks retains those tracks. The app preserves user playlists, likes and history for real tracks.

- All 13 web tests passed with npm test. The TypeScript and Vite build passed with npm run build. The built media directory contained zero files.
- At 1280 × 820 and 390 × 844 in Chrome, a fresh browser profile had no saved music, playlists, likes, recent tracks or Jump back in tiles. A mixed test profile retained its real liked song, recent track and playlist after reload.
- The live response supplied 45 cards. Verified audio playback from Trending Now and a 50-song chart. Opened a nine-song album and a 25-song editorial playlist. Song Radio returned 15 songs and started on desktop. Counts vary with the catalog.
- Flutter analysis reported the existing avoid_print notice at tool/jiosaavn_fixture_gen.dart line 20. Native code and packages were unchanged by this web task.
