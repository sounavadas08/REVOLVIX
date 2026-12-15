# Native foundation verification

Windows packaging follow-up on December 16. NSIS 3.13 packaged the existing x64 release build. A silent install on Windows 11 Pro x64 placed `app_links_plugin.dll` and `data/app.so` alongside the installed runner. The installed process started and remained responsive during the smoke check.

Date recorded 13 December 2026.

| Check | Evidence |
| --- | --- |
| Static analysis | `flutter analyze --no-pub` passed |
| Library | Real WAV imports, content deduplication, managed file recovery, search, likes and resume persistence passed |
| Compact navigation | Search and liked songs passed at a 380 × 800 viewport |
| Windows playback | Native WinRT integration passed for WAV load, progress, seek, pause and selecting the second queue item |
| Windows installation | NSIS Setup.exe installed under the user's Programs directory on Windows 11 Pro x64. The installed executable matched the release build and its main window responded |
| Android debug APK | Installed and opened the app on a headless AOSP API 35 x86_64 emulator. The system picker imported a real WAV, the app stored the managed copy, and the Android media session reported it playing |
| Android release packaging | Built the unsigned AAB with Gradle 9.5.0. Google bundletool 1.18.3 validated the bundle and generated a universal Android debug-signed preview APK. Android apksigner verified v2 and v3 signatures |
| Android preview APK | Installed and launched on the API 35 emulator. The imported library was retained across the update. The preview resumed the offline WAV, reached the 30-second endpoint, and delivered frames to Android AudioTrack |
| Cloud database | PostgreSQL 17.5 and 19.0 isolated tests passed. Hosted Supabase and PowerSync remain pending |

Packaging used NSIS 3.13 from the official portable distribution. Automatic tool approval blocked the silent Inno Setup compiler installation, so the workspace uses an NSIS script.

The Android build used a same-drive package cache, a reset of the affected Kotlin caches and workspace Gradle properties that disabled incremental Kotlin compilation. The Android OpenGLES emulator showed a fine diagonal seam on two glass gradients. Hardware profiling remains open.

The emulator checks did not establish consistent Android background playback or media-button behavior in the preview. Remaining native verification includes Windows 10, physical Android, media controls, device lifecycle and the wider codec matrix. Phase 2 stays open until its native-device criteria are met.
