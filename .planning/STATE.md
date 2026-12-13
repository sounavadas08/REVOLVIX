# Project state

Current milestone is online accounts and the first library sync path. Build from [PROJECT.md](PROJECT.md), [requirements](REQUIREMENTS.md) and [roadmap](ROADMAP.md). See [the current phase plan](phases/05-accounts-and-backend/01-PLAN.md).

## Verification status

- Git is initialized on `main`. Open GSD Core 1.25.0 is installed for Codex CLI 0.176.0-alpha.10 and recognizes the project, roadmap, state and agents.
- The workspace uses Flutter 3.50.3, Dart 3.14.3, Android SDK/API 36 and Temurin 21. Android media plugins also required SDK platform 35. There was no physical Android device attached.
- Windows 11 Pro x64 build 26300 has Visual Studio Build Tools 2026, MSVC and Windows SDK 10.0.26100. The build used standalone CMake and temporary plugin junctions in the local Flutter checkout. The normal build uses the Visual Studio CMake component and Windows Developer Mode.
- Public Obsidian captures reviewed. See [design](../docs/design.md).
- Windows Setup.exe installed and launched on Windows 11. Static analysis, two Flutter tests and one Windows playback integration test passed. See [verification](phases/02-native-foundation/01-VERIFICATION.md).
- Android API 35 emulator installed the debug APK and imported a WAV through the system picker. The release AAB validated with bundletool. Its test-signed universal APK installed, opened the retained library and played the managed WAV. Background and physical-device checks remain open.
- Spotify production integration depends on written approval for the proposed app. No live Spotify app or credential is configured. See [provider policy](../docs/provider-policy.md).
- The online slice implements optional email accounts (with email link callbacks, pasteable redirect URLs/codes, and optional OTP codes), secure session storage, device management, and account-scoped favorite and paused-resume sync. Both migrations are applied to the staging Supabase project (`chknhzxjtacizueglmvk`), and Windows/Android online builds, static/unit/SQL tests, and Android emulator account-UI smoke checks passed. Adding the Supabase Redirect URLs, interactive two-device sync, and account export/deletion remain open. See [online setup](../docs/online-setup.md) and [phase 5 verification](phases/05-accounts-and-backend/01-VERIFICATION.md).
