# YouTube playback refusal

The search ranking follow-up passed analysis and all 25 Flutter tests. Android debug and Windows x64 release builds succeeded on Windows 11 Pro, and the Windows installer was regenerated. On Android 15 emulator-5566, the title-only query `aankhein` placed Navjot Ahuja's recording first with an official JioSaavn link.

December 16 search update. The Android 15 preview with `ENABLE_JIOSAAVN_METADATA=true` displayed a first-party JioSaavn song action for Aankhein by Navjot Ahuja. Metadata results and the other catalog results arrive independently. No playback timing benchmark was recorded.

December 16, Windows 11 Pro x64. Flutter analysis passed, all eight online search tests passed including a simulated HTTP 403, and Windows release and Android debug builds succeeded. The APK installed and launched on Android 15 emulator-5566. Live playback of the reported recording and external handoff remain unverified.

December 16 JioSaavn follow-up. Updated `JioSaavnMetadataProvider` to parse `songs[].more_info` payloads and gated stream resolution behind `--dart-define=ENABLE_JIOSAAVN_PLAYBACK=true` alongside `--dart-define=ENABLE_JIOSAAVN_METADATA=true` (both default to `false` for standard builds). All 26 Flutter tests passed (`test/online_search_test.dart` updated for `songs[].more_info`); live emulator playback with `ENABLE_JIOSAAVN_PLAYBACK=true` remains unverified.
