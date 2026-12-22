# Windows lyrics and live backgrounds

23 December 2026 on Windows 11 Pro x64 build 26300.

The Windows lyrics drawer and full-screen lyrics now apply distance blur to synced lines when Blur unfocused lyrics is enabled. Live Background animates a blurred cover over a 38-second cycle in the player and lyrics views. These settings work independently of the glass toggle. High contrast disables both effects. Reduced motion and the performance tier stop artwork movement.

## Verification

- Both focused Windows widget tests passed. The shell test used generated audio and timed lyrics. It verified blur in the drawer and full player, the drawer background, and toggling the two settings off. The second test used the bundled artwork and verified a changed position after five seconds, then checked reduced motion, high contrast, performance and disabled effects.
- All 66 tests passed with `flutter test --no-pub`. Analysis of lib, test and integration_test was clean. Full `flutter analyze --no-pub` reported the existing avoid_print notice in tool/jiosaavn_fixture_gen.dart at line 20.
- Built the personal Windows release and checked the extracted NSIS payload against 38 release files and five runtime libraries. Refreshed .final/SHA256SUMS.txt. The local installer is `.final/REVOLVIX-Setup.exe` with SHA-256 `c09183533059bd2105d89f5e72d6e4b7b47d735887abe548d5c770ba4a3cb4fa`.
- The installer was not run interactively. Native playback checks used the test player. Android was not rebuilt.
