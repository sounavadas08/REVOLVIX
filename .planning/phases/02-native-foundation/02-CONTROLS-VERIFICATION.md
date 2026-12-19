# Playback control verification

20 December 2026. Flutter 3.50.3 and Dart 3.14.3 on Windows 11 Pro x64 build 26300.

- The Windows native test uses a temporary WAV, the library shell and the native player. It sends Flutter keyboard events for Space with focus on a control, repeated keydown, Space in a text field, Space outside the field on Search, and Space in Now Playing. Ctrl+K focuses Search, selects an existing query and returns to Search from the player. Run `flutter test integration_test/desktop_shortcuts_test.dart -d windows`.
- The Android 15 API 35 x86_64 emulator already handled standard media-session commands before the change. MainActivity now also routes direct headset and transport keys to the existing controller and consumes repeats and releases. The device-specific failure was not reproduced with real earphones.
- Run `scripts/test-media-buttons.ps1 -Device emulator-5554` on a test emulator. It installs a fixture app and sends eight ADB events using headset hook and media play/pause in the foreground and through the background session. The test confirmed each state change and advancing playback after resume. No commands targeted a physical phone.
- All 49 Flutter tests passed. Analysis reported only the existing avoid_print info in the untracked fixture generator.
- The Android debug APK and Windows x64 release with NSIS installer built successfully. Local personal packages are .final/REVOLVIX-Controls.apk and .final/REVOLVIX-Controls-Setup.exe. Restored the regular APK on the test emulator and confirmed Home loaded. Public release binaries are unchanged.
