# Web history, genres, playback and lyrics

23 December 2026 on Windows 11 Pro x64 build 26300, Node 24.20.0 and Chrome 159.0.8154.113.

History stores up to 200 plays and 50 distinct searches per browser origin and profile. The guest profile uses the existing storage keys and imports legacy recent tracks without inventing timestamps. Only a confirmed playing event adds a listen. Replays count separately. A pause, seek or buffering event keeps the existing entry. Both lists support replay, single removal and clearing. The web library JSON backup includes the two histories. No cross-device history sync was added.

Search has 15 genre, language and mood choices. Category browsing requests JioSaavn playlists, skips artist matches and shows up to 12 results. All and JioSaavn searches include playlist and album shelves. Details load playable songs in provider order. The same-origin Node middleware in web-app/server/music.mjs serves the catalog and audio. A static copy of dist alone cannot serve those routes.

## Verification

- All 18 tests passed with `npm test` in web-app. The TypeScript check and Vite production build passed with `npm run build`. Refreshed the local previews and ran the final Chrome flows at http://127.0.0.1:4173/ with 1280 × 820 and 390 × 844 viewports.
- All 15 categories returned playlists. In each category the first playlist returned playable songs and the playlist cover and first song artwork both returned HTTP 200. The Rock grid displayed 12 covers. The 90s Rock Hits playlist returned 70 songs. Rights filters can reduce the playable count below the catalog count.
- Live Chrome playback used an ordered 27-song Rock playlist and a six-song album. Stream requests returned HTTP 206. Checked row selection, pause and resume, next, previous, adding the whole playlist, moving, removing, clearing, seeking near the end, automatic Play next, shuffle order and replay from History.
- Verified removal, clearing, reload and search replay. Browser fixtures covered separate guest and account search history, a shared song in two different playlists, and an unavailable stream excluded from listening history. The profile test used browser storage without signing into a live account.
- Timed lyric fixtures verified zero blur on the current line and three pixels on a distant line in both the drawer and Now Playing. Checked moving artwork, reduced motion and both settings across a reload. Live lyric availability depends on the song and provider.

## Web lyric scrolling

23 December 2026. Removed the active lyric background in the drawer and full-screen player. Text scales inside a fixed-size row to preserve line breaks. A browser animation frame loop eases the lyric pane toward the current line over up to 560 ms, shortening the movement for quick cues. A new cue cancels a previous scroll. Manual wheel or pointer input interrupts the animation. Reduced motion and Performance mode center immediately.

- On Windows 11 Pro x64 build 26300, Chrome 159.0.8154.113 played a live JioSaavn stream with timed English and Hindi test lines. Checked the drawer and full-screen views at 1280 × 820 and resized the player to 390 × 844.
- Verified plain white active text (#fff) on a transparent row in both player views, stable wrapped line height and monotonic movement through 32 distinct scroll positions on the sampled two-line transition. The measured final center error was at most 0.5 CSS pixels across first and last lines, rapid seeks and player resizing. Reduced motion reached the target in one step.
- The production web build and all 18 web tests passed. Flutter analysis repeated the existing avoid_print notice in the local fixture generator. Native code and packages were unchanged.
