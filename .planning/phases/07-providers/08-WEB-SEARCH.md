# Web search verification

23 December 2026 · Windows 11 Pro 10.0.26300 · Chrome 159.0.8154.110 · Node 24.20.0

Search excludes the iTunes provider and previously saved iTunes previews. The existing Spotify playlist import fallback and saved data are unchanged. JioSaavn starts after a 220 ms pause. Secondary catalogs in All start after 550 ms. Online search requires two characters. Successful public results are reused for two minutes with a 48-entry limit. Suggestions reuse library, playlist, history and catalog data.

- All nine tests passed with `npm test` in web-app. The four search tests cover preview exclusion, Unicode and typo matching, prediction order and duplicate recordings.
- `npm run build` passed TypeScript and Vite production compilation.
- At 1280 × 800 and 390 × 844 in Chrome, verified keyboard selection, simulated touch selection, Escape, hiding stale results, and search history containing the selected term only. A seeded iTunes preview stayed out of results. No iTunes requests were observed. Repeating Tum Hi used one JioSaavn request per browser context.
- Chrome played Tum Hi Ho, advanced after a seek to 160 seconds and opened the picker on a simulated failure. Third-party playback limits described in [web playback](07-WEB-PLAYBACK.md) remain.
- Flutter analysis reported the existing avoid_print notice in tool/jiosaavn_fixture_gen.dart at line 20. This work changed only the web app and planning evidence.
