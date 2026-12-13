# REVOLVIX

REVOLVIX is a native Flutter music library and player for Windows and Android. The 0.1 development build imports user-selected audio into app-managed storage and plays it offline.

## Available in the development build

Import individual tracks on Windows or Android, or scan a selected folder on Windows. Search the local catalog, like recordings, view recent plays and resume the last recording. The player supports queue selection and reordering, seeking, repeat, shuffle, speed and volume. The visual system samples available artwork and offers reduced motion and a lower-effects mode.

The online build supports optional REVOLVIX email accounts, favorite and resume-point sync, and linked-device management. It requires a Supabase project and both migrations. [Online setup](docs/online-setup.md)

Spotify, remote streaming, shared playlists, active playback transfer, advanced DSP and the remaining platform features are future phases. See the [roadmap](.planning/ROADMAP.md), [provider policy](docs/provider-policy.md) and [privacy notes](docs/privacy.md).

## Toolchain and build

Use Flutter 3.50.3 with Dart 3.14.3. On Windows install Visual Studio's Desktop development with C++ workload and enable Windows Developer Mode for Flutter's plugin symlinks. Include the CMake and C++ ATL x64/x86 components for the Windows secure-storage plugin. Android uses JDK 21, SDK platform/API 36, Build Tools 36.0.0 and NDK 28.2.13676358. Verify toolchain paths with `flutter doctor -v`. [Windows setup](https://docs.flutter.dev/platform-integration/windows/setup) · [Visual Studio components](https://learn.microsoft.com/en-us/visualstudio/install/workload-component-id-vs-build-tools?view=vs-2026) · [Android setup](https://docs.flutter.dev/platform-integration/android/setup)

If Kotlin reports an incremental cache error on a Windows project drive that differs from the Dart package cache drive, set `PUB_CACHE` to a directory on the project drive and rerun `flutter pub get`.

```powershell
flutter pub get
flutter analyze
flutter test
flutter build windows --release
flutter build apk --debug
flutter build appbundle --release
```

Run `flutter test integration_test/native_playback_test.dart -d windows` for native import, queue, seek and pause checks with generated WAV audio. Run the same test with an attached Android device ID to verify its native path.

The Windows executable depends on the other files in its output directory. Compile the [NSIS installer](installer/REVOLVIX.nsi) after a Windows release build. Use `makensis /DCRT="<x64 MSVC redistributable CRT directory>" installer/REVOLVIX.nsi` with an existing `dist` directory. The default installer targets the current user's Programs folder and creates a Start menu shortcut. [NSIS compiler](https://nsis.sourceforge.io/Docs/)

The debug APK uses Android's debug signature. Provide an untracked `android/key.properties` with `storeFile` (relative to `android` or absolute), `storePassword`, `keyAlias` and `keyPassword` to sign a distribution build. With no signing file, the release APK and AAB are unsigned. [Android signing](https://developer.android.com/studio/publish/app-signing)

This workspace's Android preview APK was generated from the unsigned release AAB using Google bundletool. The generated APK uses a debug signing certificate for local installation. The Windows Setup.exe is unsigned. SHA-256 values for these artifacts are recorded in `dist/SHA256SUMS.txt`. [App Bundle tooling](https://developer.android.com/tools/bundletool)

## Project documentation

- [Current status and verification](.planning/STATE.md)
- [Requirements](.planning/REQUIREMENTS.md)
- [Architecture](docs/architecture.md)
- [Visual design](docs/design.md)
- [Cloud schema and verification](supabase/README.md)

Open GSD Core 1.25.0 manages project planning. With explicit installation authorization, initialize its Codex tooling using `npm exec --yes --package=@opengsd/gsd-core@1.25.0 -- gsd-core --codex --local`. [GSD Core release](https://github.com/open-gsd/gsd-core/releases/tag/v1.25.0)
