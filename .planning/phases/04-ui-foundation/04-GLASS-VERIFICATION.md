# Liquid glass verification

20 December 2026. Flutter 3.50.3, Dart 3.14.3, Windows 11 Pro x64 build 26300 and Android 15 API 35 x86_64 on emulator-5554.

Settings → Appearance → Glass quality defaults to Balanced. Performance uses one blur pass. Balanced adds a curved edge on compatible Impeller renderers. Ultra increases the refraction depth and separates colour channels near the rim. Unsupported renderers use blur, gradients and painted highlights. Turning off Glass effects or enabling high contrast makes glass surfaces opaque.

- 45 Flutter tests passed, including quality selection, preference storage, fallback rendering and high contrast. Flutter analysis reported only the existing avoid_print info in the untracked fixture generator.
- The striped backdrop test in integration_test/glass_test.dart passed on both native targets. It checks the visible difference between quality modes and compares edge pixels against the fallback when the shader API is supported.
- Android used Impeller OpenGLES. The first combined filter left underlying type too sharp. Separate blur and refraction passes improved legibility. The emulator disconnected during one launch. After restarting it, the installed Android build passed the rendering test and manual dock checks in dark and light themes. Checked Balanced and Ultra. The regular configured APK was restored after integration testing.
- Windows x64 uses the fallback when shader filters are unavailable. The release payload and NSIS installer built successfully. No physical phone, Windows installer upgrade or frame rate benchmark was tested.
- Local personal packages are .final/REVOLVIX-Glass.apk and .final/REVOLVIX-Glass-Setup.exe. Both build payloads include the configured Spotify Client ID and shader asset. Dock captures are Glass-Dark.png and Glass-Light.png in the same directory. No public binaries were replaced.
