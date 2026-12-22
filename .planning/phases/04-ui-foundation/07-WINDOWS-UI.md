# Windows web UI port

23 December 2026 on Windows 11 Pro x64 build 26300. The reference was the local Antigravity web-app source, including Sidebar, MainContent, TrackTable, PlayerBar, Overlays and AudioPipelineModal. Windows uses the new layout from 780 logical pixels wide and retains the compact interface below that width.

The desktop shell uses the native library, catalog, accounts and playback services. It includes history navigation, Home and genre filters, search, library tabs, playlist management, keyboard shortcuts, a persistent transport, queue and lyrics panels, full-screen playback, and settings. M3U and JSON entries are matched against already imported local media. The five-band editor saves presets and exports Equalizer APO text. The native Windows player does not apply live web DSP, spatial audio, silence skipping or crossfades.

## Verification

- All 65 Flutter tests passed. The new desktop widget test used a temporary WAV, a fake player, and 1366 by 820 and 780 by 590 layouts. It checked playlist parsing, preset saving, library playback, navigation history, the queue, full-screen player, settings and audio controls.
- Flutter analysis of the app and tests passed. Full analysis reported one existing avoid_print notice in the untracked fixture generator.
- Rebuilt with the shared Roboto update and reran all 65 tests. Verified the desktop shell and personal account configuration in the compiled app. Compared the bundled sidebar image with the web asset. Extracted the NSIS installer and matched 38 release files, including 11 fonts, and five runtime libraries by SHA-256.
- The installer was not interactively installed. Live audio, provider sign-in and device control were not tested in this pass.

Local installer `.final/REVOLVIX-Setup.exe` SHA-256 `d82e444110281ab424fd05a0681008fd86e3f1808648795bae3818f40fee2b5e`.
