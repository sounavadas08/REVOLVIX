# Mobile Home and playback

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
