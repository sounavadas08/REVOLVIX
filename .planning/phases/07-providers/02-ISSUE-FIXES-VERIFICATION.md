# December 20 issue fixes

Date: 20 December 2026. Scope: the user's eight Android/Windows issues.

## Implementation and remaining checks

| Request | Delivered locally | Remaining |
| --- | --- | --- |
| Email login and multi-device history | Restored integrated shell/account route; builds include both public Supabase settings; serialized saved queue correctly; enabled JioSaavn checkpoints and added migration | Hosted migrations and rollback-only cross-device database verification completed; real email authentication and two signed-in apps remain |
| Lyrics | Automatic LRCLIB lookup now covers local/downloaded tracks, accepts plain lyrics and handles unknown duration | Real-device song/lyric timing check |
| Change profile image | Account avatar remains clickable after upload; gallery on both platforms, Android camera option, bounded uploads, MIME metadata, recoverable picker errors | Avatar bucket/policies deployed; actual authenticated upload/replacement remains |
| Queue actions | Local track menu and online-result button append tracks; mixed local/remote queue controller retained | Broader live-stream queue testing |
| Android gestures | Right swipe adds local/online rows without dismissing; left swipe removes upcoming queue entries | Physical-phone gesture check |
| Demo content | Retired preview seeding/flag and excluded preview assets/audio from packages; fixture-only layout paths tolerate missing portraits | Existing separate preview installation is not erased |
| Real suggestions | Restored live JioSaavn shelves and collection navigation; empty Search also shows live shelves | Provider availability can vary |
| Artwork | Failed local-image rendering can try the online URL; imports fall back to embedded cover; Profile has Repair song artwork using high-confidence JioSaavn matches and image decoding before persistence | A cover needs an available matching catalog image; no invented covers |

The invalid local shell replacement was preserved under `.tooling/pre-fixes` before restoring the integrated shell. Other existing playback/account changes were repaired and integrated.

## Verification

- Flutter 3.50.3 / Dart 3.14.3, Windows 11 Pro x64 10.0.26300.
- 35 Flutter tests passed, including queue append/removal without replacing the current song and lyric fallback/recording-duration checks.
- 9 PGlite database tests passed, including JioSaavn checkpoints retrieved by a second device and isolation from another account. This is isolated database verification, not hosted Auth verification.
- `flutter analyze --no-pub --no-fatal-infos`: no errors/warnings; one existing info in the untracked `tool/jiosaavn_fixture_gen.dart` (avoid_print).
- Android debug APK built with account configuration. An APK inspection confirmed URL/key presence without exposing values and confirmed no bundled preview assets.
- Android 15 / API 35 x86_64 emulator: installed and launched; UI hierarchy showed live JioSaavn albums/charts, Profile artwork repair and Sign in with email; opening sign-in showed the account form. No physical device attached. Older emulator sandbox was backed up before replacing its differently signed test installation.
- LRCLIB live metadata request returned 20 matches with timed lyrics for the checked title; no lyrics text is copied here.
- Windows release built and launched. Windows native integration passed loading, seeking, playing and pausing two generated WAV fixtures. First debug launch failed due to a build-mode engine mismatch; sequential rerun passed.
- Build-mode switching can leave the debug Flutter engine in the release output because artifact timestamps match. `scripts/build-development.ps1` copies the release engine explicitly after the Windows build. The corrected release launched and the NSIS installer was rebuilt afterward.
- NSIS installer compiled from the complete release payload and MSVC CRT. New installer execution itself has not been rechecked.

## Local packages

`.final/app-debug.apk`: 299639310 bytes, debug-signed, SHA-256 `df14421ef38b5a9227de9a50aa643811cb15fa84ea447cc7860d644340e3fe9d`.

`.final/REVOLVIX-Setup.exe`: 11501534 bytes, unsigned Windows x64 installer, SHA-256 `47954fae904828b41a30e0c765c2782972e6b0dd6d0a157fa2c7c762e426391c`.

Checksums are also in `.final/SHA256SUMS.txt`. These packages are published in the December 20 development release.

## Hosted deployment and verification — completed December 20

The direct project-scoped OAuth MCP connection succeeded. The hosted project originally contained only library_schema and online_sync; listening_history was absent, with no existing avatar bucket or policies. Applied:

| Hosted version | Migration |
| --- | --- |
| 20261219205251 | listening_history |
| 20261219205252 | avatars |
| 20261219205254 | jiosaavn_history |

The [hosted smoke SQL](../05-accounts-and-backend/02-HOSTED-HISTORY-SMOKE.sql) ran successfully inside a transaction that rolled back. It created fixture-only users/sessions, registered Android and Windows devices under the authenticated role, wrote JioSaavn and YouTube checkpoints, asserted that Windows retrieves the archived JioSaavn position and current checkpoint, and checked another account sees no history and cannot read the first account's device. A follow-up query confirmed zero remaining fixture devices. This verifies deployed database RPCs with controlled session claims; it does not test email delivery or real mobile/desktop login tokens.

Post-deployment checks: listening_history exists with RLS enabled; sync_apply accepts JioSaavn IDs; the public avatar bucket has a 5 MB limit and four access policies. No real user history was queried during this verification.

Remaining interactive checks: real email confirmation/password recovery, signing into both installed apps, observing sync through their UI, and uploading/replacing a real profile image. The December 20 development release includes these local builds.
