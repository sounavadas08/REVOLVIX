# REVOLVIX build artifacts

Publish the current Android APK and Windows installer in `.final`. Replace each artifact after its corresponding build and packaging steps succeed.

- Android uses `.final/app-debug.apk`.
- Windows uses `.final/REVOLVIX-Setup.exe`. Build the installer with `installer/REVOLVIX.nsi` using the full Flutter Windows release directory as the payload. That directory supplies the runner, plugin DLLs and app data.
