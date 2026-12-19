# Personal playlist import verification

20 December 2026, Windows 11 Pro x64 build 26300. See [setup](../../../docs/provider-policy.md#personal-playlist-import).

- 43 Flutter tests passed with SPOTIFY_PERSONAL=true. Tests cover Apple Music query exclusion, the browser loopback callback with invalid and valid state, PKCE exchange with a fixture server response, playlist pagination, ownership, skipped entries, duplicates, order, variant and duration checks, personal Client ID validation and opening a saved JioSaavn list.
- Flutter analysis reported only the existing avoid_print info in the untracked fixture generator.
- Personal Windows x64 release and NSIS installer built. The installed Windows app was already running and was left alone.
- Personal Android debug APK built and installed on emulator-5554, Android 15 API 35 x86_64. Verified Home shows Log in to Spotify and the setup dialog opens. No physical phone used.
- The local public Client ID was blank. Live OAuth, account permissions and playback after a real transfer remain unverified. The personal binaries remain local in .final. Public builds omit the importer by default.
