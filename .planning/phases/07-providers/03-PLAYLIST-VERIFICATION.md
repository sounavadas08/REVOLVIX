# Playlist playback verification

20 December 2026. Scope: full playlist queues, replacing the previous playlist and a header play/pause control.

## Behavior

- Selecting a song inside a local playlist, album/collection or JioSaavn collection loads that collection as the queue. Playback starts at the selected song at 0:00, with the remaining songs following in playlist order.
- Starting another playlist replaces the old queue, including when the selected song occurs in both playlists. Opening a collection without selecting Play or a track does not interrupt current playback.
- The control beside the collection name displays Pause for the active playing playlist. Pause stops playback. Pressing Play starts the playlist again at its first track at 0:00, including after pausing it. The mini-player's normal resume control remains available.
- Local collection menus preserve the collection context. The header button disables when the local playlist becomes empty.
- Online collection sources resolve with at most four concurrent requests. The selected song must resolve before replacing the queue; unavailable neighbors are omitted with a notice. A later playback request invalidates an older loading playlist. Profile reset also cancels pending collection work.
- Starting a playlist turns shuffle off so its initial queue plays in listed order. Repeat settings remain user-controlled.

## Evidence

- 40 Flutter tests passed. Added tests cover selected-middle-track ordering/advancement, replacement with overlapping songs, stale asynchronous request cancellation, unavailable neighbors and an unavailable selected song preserving the old queue.
- The existing collection/dock widget test now exercises the playlist header play, pause and restart-at-zero controls.
- Windows native integration passed with two generated WAV fixtures. It verifies full local playlist setup, advancing to the next song, replacing with a different playlist containing the current song, removal of the prior queue and a fresh starting position. Native playback state/index assertions wait for their platform streams.
- `flutter analyze --no-pub --no-fatal-infos` has no errors/warnings; the existing untracked fixture generator retains an avoid_print info.
- Native host: Windows 11 Pro x64 10.0.26300, Flutter 3.50.3 / Dart 3.14.3. Android targets API 36; emulator inspection uses Android 15 / API 35 x86_64. No physical Android device was used; a subsequently attached phone was left untouched.

Fresh packages and checksum/launch checks are recorded below. Physical-device playlist interaction and a long online listening session remain manual checks.

## Packages

`app-debug.apk`: 299648804 bytes, SHA-256 `3f12a8b9922509d9171929ed3c8d33ac965b05459589f86834841daf65bf01f0`.

`REVOLVIX-Setup.exe`: 11505275 bytes, SHA-256 `410d8d31cb6ef8abd4c3c54de8d30a19f568df394de51640967fb6a50cb56860`.

Windows release launch succeeded after the final build. NSIS compiled the complete release payload. The APK and installer are in `.final`, with `SHA256SUMS.txt`.

Android 15 / API 35 x86_64 (emulator-5554) native integration also passed with the same generated WAV fixtures, including advancement and replacing the previous queue. The final regular APK was reinstalled afterward; no physical-device installation was changed.

Final regular-APK UI inspection opened a live JioSaavn album and confirmed the header exposes Play playlist from beginning. No live song was played for this inspection.
