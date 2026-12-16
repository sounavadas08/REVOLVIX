# Mobile Home and playback

The JioSaavn Home shelves passed analysis and all 28 Flutter tests on Windows 11 Pro x64. Android debug and Windows release builds succeeded. A live provider check loaded all 50 entries in Hindi India Superhits Top 50. Android 15 emulator-5566 displayed Trending Now, opened that chart from Home and showed its first track, Dilruba Dilnasheen. The device check covered browsing and track selection availability.

December 16 genre and navigation update. All 24 Flutter tests passed and analysis reported no issues on Windows 11 Pro x64. The Android debug APK installed and launched on Android 15 emulator-5566. The Home genre shelf opened Hindi pop, and tapping Aankhein opened Search with the official JioSaavn result visible.

December 16. On Windows 11 Pro x64, analysis passed and all 23 Flutter tests passed including timed lyric seeking and offline search recall. Android debug and Windows release builds succeeded with the two public Supabase defines. Android 15 emulator-5566 opened the email form and retained a guest search through force-stop and cold launch. LRCLIB returned timed candidates for Dil Diyan Gallan by Atif Aslam. Full live playback alignment and authenticated login remain open.

## Theme preview, December 15

After the compact transport changed to a single row, the isolated UI preview again passed analysis and all 20 tests on Windows 11 Pro x64. The Android debug APK rebuilt and refreshed `.tooling/REVOLVIX-theme-preview.apk`. Dock geometry was checked against the supplied recording during implementation; a side-by-side device capture of this revision is still pending.

On the Windows 11 Pro x64 development host, an isolated copy of the UI with the three account files from commit `efa3920` passed Flutter analysis and all 20 tests, including switching the Settings toggle in both directions at 380 × 800. The Android debug build succeeded; the preview is at `.tooling/REVOLVIX-theme-preview.apk`. The current combined workspace still has compile errors in the pending account edits. No Android device was attached for this theme pass. Cold-start persistence and visual comparison with the reference remain device checks.

## Home and mini-player

The compact Home screen uses four recently imported tracks for Quick picks and local playback history for Listen again. All, Liked and Recent select different views. The mini-player exposes inline transport, a navigation toggle and a tap target for Now Playing. Frames 1–4 of the supplied reference informed the two dock states.

The 380 × 800 widget check exercised the three filters, search and likes. All 15 Flutter tests passed and analysis reported no issues. The Android debug APK installed on the Android 15 API 35 x86_64 emulator at 1080 × 2400. With the existing WAV fixture, the Home track opened inline transport. Switching to navigation and back, then tapping the track title, opened Now Playing. Local screenshots are under `.tooling/verification/04-ui-foundation/`. Multi-track skip and album-art appearance were outside this single-track device check.

The Windows x64 release also built on Windows 11 Pro build 26300. This pass used the Android emulator for interactive verification.

## Expanded player

On 15 December 2026, REA CLI 6.7.0 inspected the supplied Obsidian Music APK. Its SHA-256 digest `dc5ffb93873a939f2d27dcdce63e11be749f7066ca7f836e9781f1ce0e0f96fe` matches the [v3.5.1 release](https://github.com/Varun7009/Obsidian-Music/releases/tag/v3.5.1). REA returned evidence ID `ev_63732cc73f287f9993cbc12e7ff26c8e466b4aed11ea8f162c14844bdcfec2b9`. The separate 1080 × 2376 recording runs for 48.34 seconds. Its app version is unconfirmed.

The twelve supplied frames show a compact library/navigation dock, a dock with inline transport, and the expanded player. Frames 5 and 6 show a left collapse control, centered heading, square cover, centered song information, seek track, three transport controls and a separate action row. REVOLVIX uses the current track and its existing playback actions in this layout.

On Windows 11 Pro build 26300, all 15 Flutter tests passed, Flutter analysis reported no issues, and the Android debug APK built. On the Android 15 API 35 x86_64 emulator at 1080 × 2400 and 420 dpi, the APK installed, the system picker imported the WAV fixture, and tapping the library track and then the dock artwork opened Now Playing. A screenshot showed the fallback cover, centered title, seek bar, primary transport, secondary controls and volume slider on one screen. The fixture had no embedded cover or artist. Full visual parity, gesture timing, and physical-device checks remain open.


## Portrait music UI, 16 December 2026

The [UI guide](03-UI-SPEC.md) lists the components and run commands. The regular build retains the existing local library and catalog. The preview has a separate package, callback scheme and data directory. It includes a sample profile, 12 short playable tracks, four portraits and original timed lyrics. The preview simulates quality upgrades, advanced DSP preferences and video collections. It reports the actual MP3 format during normal playback.

### Visual checks

Reviewed the 48.34-second supplied recording, twelve extracted frames and the additional Home capture against emulator renders. The reference contact sheets remain under `.tooling/verification/`. The new full-size captures, artwork prompt and original image atlas remain in `.tooling/verification/04-ui-foundation/rebuild/`. The local gallery is `.final/REVOLVIX-Screens.html`.

| Reference | Checked and adjusted | Remaining differences |
| --- | --- | --- |
| Home frames 1, 2 and 9 through 12 | One-line time-of-day subtitle, four 50 dp rows per page, compact cover actions, peeking carousels, faded header and independent shelf positions after navigating away | The requested playlist tile leads Home. The recording starts lower in the feed. Content, profile, font metrics and selected green accent differ. |
| Dock frames 3, 4, 7 and 8 | Ring and artwork transition, sliding highlight, song title, Play, Next and collapse controls | Expanded controls sit above the tabs to keep all destinations available. The reference replaces the tabs. |
| Now Playing frames 5 and 6 | Cover-driven blur, 28 dp cover corners, heart states, 84 dp play button, glowing progress, time readout, swipe down | The written request places download at top left and retains the dock. The recording has a collapse control and no persistent four-tab row. The artwork and lyrics are original. |
| Additional Home capture | Square covers, artist circles, section gaps and mix overlays | Preview covers, playlist names, image crops and gradient colors differ. |
| Splash, Search, Profile, Options, Lyrics, Queue | Reviewed against the written specification. Confirmed centered lyric highlighting, size menu, LRC LIB picker, focused search above the keyboard, 19 categories, preference navigation and queue reordering | The supplied recording contains no matching frames for a pixel comparison. System insets, blur sampling, native icons and transition timing vary by renderer. |

### Verification and builds

- Flutter 3.50.3 and Dart 3.14.3 on Windows 11 Pro x64 build 26300. Six targeted library shell checks and all 29 Flutter tests passed. `flutter analyze --no-pub lib test integration_test` reported no issues. Repository-wide analysis reported one existing `avoid_print` info in the separate untracked `tool/jiosaavn_fixture_gen.dart` at line 20. Logs are in `.tooling/dock5-targeted.log` and `.tooling/rebuild-check-*.log`.
- Android 15 API 35 x86_64, Revolvix_API_35 emulator-5566, 1080 × 2376, 420 dpi with gesture navigation. Tested both host graphics and software graphics during the rebuild. An earlier software-rendered run stopped during startup. The final Android preview shares a rendered launch resource with the platform splash and launched successfully on software graphics. The emulator size and navigation mode were restored.
- Exercised Home, Quick Picks paging and returning from Search, settings toggles and a choice route, per-song menus, album details, artwork ring, playback, lyrics, queue drag and swipe-down mini-player. The reordered queue showed Paper Skies move from first to fourth in Next Up. The final preview log check found no Dart exception or layout overflow.
- Both APKs were built using `flutter build apk --debug --no-pub` and verified with Android Build Tools 36.0.0 apksigner. The regular package is `com.revolvix.music` and the preview is `com.revolvix.music.preview`. The Windows x64 release and full-payload NSIS installer built successfully. This iteration exercised the Android preview, leaving the separately signed regular app on the emulator intact. Physical hardware, live account flows, native voice input, file export and a fresh Windows installation remain unverified in this pass.
- Extracted the 114-file `.final/REVOLVIX-Flutter.zip` into a separate directory. Offline package resolution succeeded, `flutter analyze --no-pub` found no issues and all 29 tests passed again. See `.tooling/rebuild-archive.log`. The offline gallery opened in Edge with 20 original 1080 × 2376 captures.

## Persistent playback and lyric transitions, 16 December 2026

The compact player now includes a progress ring and a Play or Pause target next to the tab bar. In the full player the ring minimizes Now Playing. After a swipe down, playback controls stay expanded across tab changes and collection or preference routes. Search with the keyboard and full-screen Lyrics keep compact transport. The initial splash precedes the dock, and a modal takes input until dismissed.

- Rechecked the preview on Android 15 API 35 x86_64, emulator-5566 at 1080 × 2376 and 420 dpi. Confirmed the compact player in Search, Library, album details, Settings and Lyrics, plus the expanded player on a settings choice page. The offline gallery now contains 22 captures. The reference uses a single artwork button in the resting state. This revision adds adjacent playback access to satisfy the persistent mini-player requirement.
- A playback capture exposed a transient oversize line when lyrics wrapped. The viewer now measures each line at its active size, constrains its scale transition and keeps the text centered. Checked English and Hindi lyrics in Medium and Large, switching back at the same playback position. Android logged MediaCodec teardown warnings on a track switch. Subsequent playback and navigation succeeded, with no Flutter overflow or unhandled exception.
- Seven targeted widget and playback checks passed, including the new flow across tabs, playback, lyrics, toggles, choice screens, removing a song from a playlist and scrolling through the last category. All 30 tests passed. Static analysis of the app and tests passed. Repository-wide analysis retains the separate fixture generator info described above. See `.tooling/persist-5.log` and `.tooling/portrait-final-*.log`.
- Both Android packages were rebuilt and signatures verified. Windows 11 Pro x64 build 26300 produced the full Windows release installer. The freshly extracted source archive resolved its locked dependencies offline, passed analysis without diagnostics and passed all 30 tests. See `.tooling/persistent-archive.log`. Restored the emulator to 1080 × 2400 with its previous navigation mode.
