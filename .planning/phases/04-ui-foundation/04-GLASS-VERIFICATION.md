# Liquid glass verification

20 December 2026. Flutter 3.50.3, Dart 3.14.3, Windows 11 Pro x64 build 26300 and Android 15 API 35 x86_64 on emulator-5554.

Settings → Appearance → Glass quality defaults to Balanced. Performance uses one blur pass. Balanced adds a curved edge on compatible Impeller renderers. Ultra increases the refraction depth and separates colour channels near the rim. Unsupported renderers use blur, gradients and painted highlights. Turning off Glass effects or enabling high contrast makes glass surfaces opaque.

- 45 Flutter tests passed, including quality selection, preference storage, fallback rendering and high contrast. Flutter analysis reported only the existing avoid_print info in the untracked fixture generator.
- The striped backdrop test in integration_test/glass_test.dart passed on both native targets. It checks the visible difference between quality modes and compares edge pixels against the fallback when the shader API is supported.
- Android used Impeller OpenGLES. The first combined filter left underlying type too sharp. Separate blur and refraction passes improved legibility. The emulator disconnected during one launch. After restarting it, the installed Android build passed the rendering test and manual dock checks in dark and light themes. Checked Balanced and Ultra. The regular configured APK was restored after integration testing.
- Windows x64 uses the fallback when shader filters are unavailable. The release payload and NSIS installer built successfully. No physical phone, Windows installer upgrade or frame rate benchmark was tested.
- Local personal packages are .final/REVOLVIX-Glass.apk and .final/REVOLVIX-Glass-Setup.exe. Both build payloads include the configured Spotify Client ID and shader asset. Dock captures are Glass-Dark.png and Glass-Light.png in the same directory. No public binaries were replaced.

## Windows installer refresh

22 December 2026 on Windows 11 Pro x64 build 26300. Rebuilt the personal Windows release after the Liquid Glass changes. All 64 Flutter tests passed and flutter analyze --no-pub lib test integration_test found no issues. Extracted the NSIS installer and matched all 26 release files and five runtime libraries by SHA-256. No interactive installation or frame-rate benchmark was performed.

.final/REVOLVIX-Setup.exe SHA-256 a6b3c8c50e8cc6ac42d15242f475e18b4746eb3ef45782539b38ef7d5461ae8b

## Public development release

[December 22 downloads](https://github.com/sounavadas08/REVOLVIX/releases/tag/build-2026-12-22-liquid-glass) were rebuilt from 60f8d88 on Windows 11 Pro x64 build 26300. Both public builds contain the account configuration and omit the personal Spotify client ID. APK archive integrity and signature passed. The signing certificate matches the previous public build. All 26 extracted Windows release files and five runtime libraries matched their sources. No device benchmark or interactive installation was performed.

- app-debug.apk SHA-256 fcaca768fe469096b705242b6c3717ed2fe29d8969215d5c7c7e4274023d3cc0
- REVOLVIX-Setup.exe SHA-256 fb23c0f65ee02d1a288dfe13cb56d62e085fc1af029fd148e26ad4f67ec03fe1
