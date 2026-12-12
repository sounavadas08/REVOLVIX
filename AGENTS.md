# Working on REVOLVIX

- Use Open GSD Core and start with [.planning/STATE.md](.planning/STATE.md). Keep verification evidence with the matching phase and update the state when scope or evidence changes.
- Implement feature code in Flutter and Dart. Native Android and Windows adapters belong at platform boundaries. Keep provider data, media capabilities and authentication independent.
- Use real user-selected media for local workflows and test fixtures for automated verification. Keep unreleased provider capabilities out of the normal product navigation.
- Run targeted tests, `flutter analyze` and the relevant native build before claiming completion. Record devices and OS versions for native checks.
- Keep secrets, SDKs, generated build output, platform signing material and reference screenshots out of Git. Preserve dependency lockfiles.
