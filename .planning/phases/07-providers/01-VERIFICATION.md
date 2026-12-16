# YouTube playback refusal

The JioSaavn fallback passed analysis and all 27 Flutter tests. Android debug and Windows x64 release built, and the NSIS installer was regenerated on Windows 11 Pro. On Android 15 emulator-5566, attempting Navjot Ahuja's Aankhein displayed Find on YouTube after in-app playback failed. The action retained the title and artist, selected YouTube, and displayed the official audio and lyrical video among its results. Playback through either result was outside this check.

The search ranking follow-up passed analysis and all 25 Flutter tests. Android debug and Windows x64 release builds succeeded on Windows 11 Pro, and the Windows installer was regenerated. On Android 15 emulator-5566, the title-only query `aankhein` placed Navjot Ahuja's recording first with an official JioSaavn link.

December 16 search update. The Android 15 preview with `ENABLE_JIOSAAVN_METADATA=true` displayed a first-party JioSaavn song action for Aankhein by Navjot Ahuja. Metadata results and the other catalog results arrive independently. No playback timing benchmark was recorded.

December 16, Windows 11 Pro x64. Flutter analysis passed, all eight online search tests passed including a simulated HTTP 403, and Windows release and Android debug builds succeeded. The APK installed and launched on Android 15 emulator-5566. Live playback of the reported recording and external handoff remain unverified.

December 16 JioSaavn follow-up. Updated `JioSaavnMetadataProvider` to parse `songs[].more_info` payloads and gated stream resolution behind `--dart-define=ENABLE_JIOSAAVN_PLAYBACK=true` alongside `--dart-define=ENABLE_JIOSAAVN_METADATA=true` (both default to `false` for standard builds). All 26 Flutter tests passed (`test/online_search_test.dart` updated for `songs[].more_info`); live emulator playback with `ENABLE_JIOSAAVN_PLAYBACK=true` remains unverified.

## Live playback and offline saves, 16 December 2026

The preview and regular app now use the same online search controller. Select JioSaavn or YouTube to isolate a service. The Offline filter reads the device library. The previous flag-based entry above describes an earlier build.

On Android 15 (API 35, x86_64, emulator-5566, 1080 × 2376), the preview found Tum Hi Ho through JioSaavn. Playback advanced past 00:20. The player arrow saved a 10,288 KiB M4A. After reinstalling with data preserved and restarting, the Offline filter returned the song and the player started the local copy. YouTube search returned Big Buck Bunny trailer. The initial Android player failed with CleartextNotPermittedException on 127.0.0.1. Passing headers directly to the native engine restored playback, with the clock advancing past 00:40. The player menu saved a 1,020 KiB M4A. A separate YouTube search result saved a 532 KiB M4A. The device remained connected during the Offline check.

The examples demonstrate availability for these recordings during testing. JioSaavn offline saves check the current cache rights and reject unavailable media. YouTube access and formats vary by recording. Windows requires yt-dlp. Saved audio is app-managed and the preview library is separate from the regular app.

The final Android preview update retained both downloaded titles. Playing the trailer through Offline displayed M4A and advanced to 00:04. The original emulator size and navigation mode were restored. The regular APK was built only.

Windows 11 Pro x64 build 26300, Flutter 3.50.3, Dart 3.14.3. Live provider checks imported JioSaavn audio (10,527,454 bytes) and yt-dlp audio (10,264,233 bytes) into a temporary library. Windows audio output was not checked. The x64 release, NSIS installer and both Android debug variants built successfully. The 32 tests passed in the workspace and again in a fresh extraction of the source archive. The extracted project passed analysis. Workspace analysis reported one existing avoid_print info in tool/jiosaavn_fixture_gen.dart.

## Release checks, 17 December 2026

The changed app, asset and test files matched the December 16 source archive after line ending normalization. The extracted project passed Flutter analysis and all 32 tests again. The regular APK matched the Android build output by SHA-256. The release uses the existing December 16 native packages and the device coverage described above.
