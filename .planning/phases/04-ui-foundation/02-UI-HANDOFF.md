# Obsidian mobile UI handoff

Start here when resuming the mobile UI. The current target is the path from Home through the compact dock to Now Playing, lyrics and back. REVOLVIX should render its own track metadata and keep its playback, likes, playlists and accessibility behavior functional throughout.

## Reference material on this machine

- The supplied Android APK is at `~/Downloads/ObsidianMusic-v3.5.1.apk`. Its SHA-256 is `dc5ffb93873a939f2d27dcdce63e11be749f7066ca7f836e9781f1ce0e0f96fe`.
- Open `.tooling/reference/Player.jpg` for Now Playing and `Lyrics.jpg` for lyrics. `Pill.jpg` depicts the Android media-output card. The recording supplies the in-app dock reference. Use the supplied recording for transitions. Its version is unconfirmed. If a still and a video frame differ, identify the source used for that screen in the verification notes.
- Earlier REVOLVIX device captures are in `.tooling/verification/04-ui-foundation/`. Keep reference media and comparison captures local. The earlier device checks are documented in [01-VERIFICATION.md](01-VERIFICATION.md).

## Current checkpoint — portrait Now Playing

Use Obsidian for layout and interaction. REVOLVIX has its own two palettes. The dark canvas is near-black `#080B09` with green `#68DC92`; the light canvas is cream `#FFF7E5` with green `#19663A`. Source both from `revolvixTheme` in `lib/design_system/liquid_glass.dart`. Use the active Material color scheme for text, icons, selection and modal surfaces. Keep album art in its original colors.

Settings → Appearance → Dark mode changes the entire app. The app opens in dark mode on first launch and stores the selection in the local library under `theme`. On handoff, exercise both directions of the switch, reopen the app, and compare Home, the dock, Now Playing and lyrics in each palette. Check that switching while music is playing preserves the current track and position.

The current Flutter screen already has the header, square artwork, left-aligned track details, overflow menu, seek bar, transport and action buttons. This pass adds a downward header arrow, adjusts the heading typography, fades the bottom of the portrait cover and changes the trailing time to remaining time. Scrubbing should update elapsed and remaining time together. Unknown duration displays a dash. The wide player shares the timer.

## Compact dock checkpoint

Open the local contact sheet at `~/.gemini/antigravity-cli/brain/16d85e62-ea42-4f3a-8005-f4fc843267e9/scratch/video_sheet.png`. Read the seven columns left to right. Row 2, columns 3–5 show the navigation dock, transport dock and expanded player in sequence.

| State | Visible arrangement | Interaction to preserve |
| --- | --- | --- |
| Navigation with a track | Four destinations in one capsule, circular cover on the right | Tap the cover to expose transport |
| Compact transport | Separate destination button on the left. In the capsule, circular cover, one ellipsized title, round play/pause and next | Tap title or art to expand, use the left button to return to navigation |
| Expanded player | Square cover above track details, time and transport | Collapse to Home and retain the selected track |

This pass makes the transport capsule one row and moves the artist into the title's accessibility label. Elapsed time is available in Now Playing. For the next visual pass, load two local tracks including one with embedded art and a long title. Capture both dock states at the same viewport in each theme. Compare their height, artwork alignment and gap to the detached button; verify that next changes the title and that play/pause keeps the dock in place. Start edits in `PlaybackDock` for the capsule and `LibraryShell` for the two-state arrangement.

## Resume in this order

1. **Compare the player on Android.** Use a local track with embedded artwork and known duration, open the player from the dock and capture it at the emulator's recorded resolution. Compare against `Player.jpg` at equal width. In the 1080 px still the square cover spans approximately x=80–1000 and starts near y=175. Its bottom edge blends into the background. Check the space below the cover, title and menu alignment, thin seek track, centered play button and four circular actions. Tune portrait layout in `lib/features/playback/player_view.dart`. Check small-height scrolling and a missing-cover track as well.
2. **Match both dock states.** Compare the navigation and transport recording frames to the compact shell in `lib/app/library_shell.dart` and `PlaybackDock` in the player file. Capture the navigation state and the inline transport state with the same track. Verify switching states, opening the player, pausing and skipping to a second track.
3. **Match lyrics and the return path.** Compare `Lyrics.jpg` against `lib/features/lyrics/lyrics_sheet.dart` using a local lyrics fixture. Check the active line, text wrapping and scroll position. Dismiss lyrics, collapse the player and confirm the same track and position remain in the dock.
4. **Record the result.** Run the shell and lyrics widget tests, Flutter analysis and the Android debug build. Record OS, device, viewport, fixture, the screens compared and remaining visible differences in the verification file. Update this checkpoint and the state link before switching agents. Claim visual parity only for screens actually compared.

## Verification status at handoff

The December 15 compile errors in `cloud_account.dart` and `sync_cache.dart` are resolved, and the combined workspace passes `flutter analyze`, all 26 Flutter tests (including shell/theme/Now Playing tests), and the Android/Windows builds. Side-by-side emulator visual comparison against `Player.jpg`, `Lyrics.jpg`, and the dock frames in both themes remains pending on-device capture.
