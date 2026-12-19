# REVOLVIX

REVOLVIX is a Flutter music player for Android and Windows. Import your own audio, search online catalogs and keep eligible tracks in a local library for offline playback.

## Latest APK and Windows installer

[December 16, 2026 development build](https://github.com/sounavadas08/REVOLVIX/releases/tag/build-2026-12-16) (0.1.0+1)

| Platform | Download | Build |
| --- | --- | --- |
| Android | [app-debug.apk](https://github.com/sounavadas08/REVOLVIX/releases/download/build-2026-12-16/app-debug.apk) (249 MiB) | Regular app, debug-signed |
| Windows x64 | [REVOLVIX-Setup.exe](https://github.com/sounavadas08/REVOLVIX/releases/download/build-2026-12-16/REVOLVIX-Setup.exe) (12.4 MiB) | Unsigned installer |

These builds are for testing. Compare the downloaded file's SHA-256 hash with [SHA256SUMS.txt](https://github.com/sounavadas08/REVOLVIX/releases/download/build-2026-12-16/SHA256SUMS.txt).

## What's new

- Browse trending music, charts, new releases and editorial playlists on Home. Open an album or playlist to see its tracks in order.
- Search by title or artist, play available JioSaavn and YouTube results and reopen saved tracks from the Offline filter.
- Keep playback controls visible across tabs and follow timed lyrics with adjustable text size.

All 32 Flutter tests passed and analysis found no issues in the extracted source. Live playback and offline saves were tested in the separate Android 15 preview. The regular APK was built only. Windows 11 checks covered audio imports and packaging. Windows audio output and physical Android devices remain unverified. [Verification notes](.planning/phases/07-providers/01-VERIFICATION.md#live-playback-and-offline-saves-16-december-2026)

## Progress so far

Status reviewed December 20, 2026. The latest published packages are the December 16 development build linked above; they do not include subsequent uncommitted workspace changes.

| Area | Completed in the development build |
| --- | --- |
| Local library | User-selected audio imports, Windows folder scanning, favorites, recent plays and offline library access |
| Playback | Persistent mini-player, queue editing, seek, repeat, shuffle, speed and volume controls |
| Discovery | Live JioSaavn Home shelves, album and playlist track lists, ranked catalog search and YouTube search |
| Offline music | Saving eligible tracks from the player and reopening downloaded audio |
| Interface | Portrait Home, Search, Library and Profile views, light/dark themes and expanded Now Playing |
| Lyrics | Timed lyrics, adjustable text size, LRCLIB lookup and local lyric import/editing |
| Accounts | Optional email sign-in, secure sessions, linked-device management, export/deletion and implemented favorite/resume sync; hosted verification remains open |
| Distribution | Android debug APK, Windows x64 installer and published SHA-256 checksums |

Remaining verification includes physical Android devices, Windows audio output, hosted account flows and two-device sync. Spotify integration and the other planned capabilities remain on the [roadmap](.planning/ROADMAP.md). See the [project state](.planning/STATE.md) for the detailed evidence and open work.

## Search and save music

Both builds support live search. Enter a title or artist and select **JioSaavn** or **YouTube** to narrow results. Android includes yt-dlp. On Windows install yt-dlp on PATH or with WinGet. Provider availability depends on the recording and your connection.

For eligible tracks, tap the download arrow in Now Playing or choose **Save to offline library** in the three-dot menu. Find saved audio in Library or select **Offline** in Search. Each build keeps its own files in app storage. Uninstalling the app removes that library on Android. Save only recordings you have permission to keep.

## Run the portrait UI preview

Connect an Android device or start an emulator, then use the project root.

```powershell
flutter pub get
flutter run --dart-define=REVOLVIX_UI_PREVIEW=true
```

REVOLVIX Preview has its own Android package and library. It opens with 12 short playable demo tracks, original covers, sample lyrics and artist portraits. No account or API key is required. Tap a song or the artwork ring to open Now Playing. Swipe down on the artwork to expand the transport above the tabs. That choice follows you to other tabs and collection pages. Tap the down arrow to return to the compact player. Its artwork ring shows progress, and the adjacent button plays or pauses the track even in Lyrics. In Lyrics, **A** changes text size and **LRC LIB** opens sources and translation.

Run `flutter run` without the preview flag for the regular library. Video cards, quality upgrades, advanced audio preferences and the demo profile are UI examples in the preview. See the [portrait UI guide](.planning/phases/04-ui-foundation/03-UI-SPEC.md).

## Available in the development build

Import individual tracks on Windows or Android, or scan a selected folder on Windows. Search the local catalog, like recordings, view recent plays and resume the last recording. The player supports queue selection and reordering, seeking, repeat, shuffle, speed and volume. The visual system samples available artwork and offers reduced motion and a lower-effects mode.

The online build supports optional REVOLVIX email accounts, favorite and resume-point sync, and linked-device management. It requires a Supabase project and both migrations. [Online setup](docs/online-setup.md)

Spotify integration, shared playlists, active playback transfer, advanced DSP and the remaining platform features are future phases. See the [roadmap](.planning/ROADMAP.md), [provider policy](docs/provider-policy.md) and [privacy notes](docs/privacy.md).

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


## Project documentation

- [Current status and verification](.planning/STATE.md)
- [Requirements](.planning/REQUIREMENTS.md)
- [Architecture](docs/architecture.md)
- [Visual design](docs/design.md)
- [Cloud schema and verification](supabase/README.md)

Open GSD Core 1.25.0 manages project planning. With explicit installation authorization, initialize its Codex tooling using `npm exec --yes --package=@opengsd/gsd-core@1.25.0 -- gsd-core --codex --local`. [GSD Core release](https://github.com/open-gsd/gsd-core/releases/tag/v1.25.0)
