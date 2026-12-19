# Personal playlist import verification

20 December 2026, Windows 11 Pro x64 build 26300. See [setup](../../../docs/provider-policy.md#personal-playlist-import).

- 43 Flutter tests passed with SPOTIFY_PERSONAL=true. Tests cover Apple Music query exclusion, the browser loopback callback with invalid and valid state, PKCE exchange with a fixture server response, playlist pagination, ownership, skipped entries, duplicates, order, variant and duration checks, personal Client ID validation and opening a saved JioSaavn list.
- Flutter analysis reported only the existing avoid_print info in the untracked fixture generator.
- Personal Windows x64 release and NSIS installer built. The installed Windows app was already running and was left alone.
- Personal Android debug APK built and installed on emulator-5554, Android 15 API 35 x86_64. Verified Home shows Log in to Spotify and the setup dialog opens. No physical phone used.
- The initial build used a blank Client ID to test manual setup.

## Configured personal builds

The shared public Client ID is configured in the ignored .env file. All 43 tests passed with the configured ID. Analysis still reported only the untracked fixture generator info. The Windows release payload and Android APK both contain the ID and Continue with Spotify label. NSIS produced .final/REVOLVIX-Personal-Setup.exe and the Android build produced .final/REVOLVIX-Personal.apk.

On emulator-5554, tapping Continue with Spotify opened Spotify's login page without a developer prompt. No credentials were entered. Live consent, playlist retrieval, playback after transfer and Windows interactive sign-in remain unverified. Packages are local only.
