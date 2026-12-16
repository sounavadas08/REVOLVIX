# REVOLVIX portrait UI

Flutter and Dart render the mobile shell. Android uses native activities for speech input and saving a copy through the system document picker. The phone layout uses logical pixels, targets 412 × 905 dp at 1080 × 2376 px, and uses the platform status and navigation insets. Windows keeps the responsive wide layout.

## Visual contract

- Dark Home, Search and Settings use a black canvas, charcoal controls, white primary text and muted gray supporting text. REVOLVIX green identifies the selected destination. The selected Home filter uses a white pill.
- The base phone gutter is 16 dp. Row art is 50 dp with a 14 dp radius. Section headers use 23 dp heavy sans, song names use 15 dp semibold, and metadata uses 13 dp. System sans keeps platform glyph coverage.
- The floating dock, artwork ring, and modal surfaces use translucent gradients, light rims and clipped backdrop blur. Motion is 280 ms by default. The artwork travels between the dock and player when motion is enabled. The compact player has a 48 dp artwork target with a progress ring and its own Play or Pause control. In Now Playing, the ring collapses the full player.
- The demo uses 12 original photographic covers and four distinct artist portraits. Its local playback, queue, favorites, search, timed lyrics and export share the same Flutter widgets and controllers as the regular app. Preview-only quality, video and DSP controls demonstrate the UI. The native build sets a separate Android package ID and callback scheme for the preview.

## Interaction checks

- Home opens a liked collection, plays Quick Picks in context, pages four rows at a time, remembers selection and exposes playlists, albums, and artist collections. Covers and mixes snap into position.
- Search opens without the keyboard. Focus exposes Cancel and the playlists shortcut. Local history can be replayed or removed. The grid and Recents share a scroll view. Category cards open a query or a preview selection.
- Profile exposes the local or account identity. The preview adds interactive audio and appearance preferences. The regular app retains sign-in, local import, media server, theme, effects and reduced-motion controls.
- Now Playing opens from the compact dock via shared artwork. Swipe down on the artwork or header to expand inline transport. The expanded mode persists across tabs, settings choices and collections. Focused Search with the keyboard and full-screen Lyrics use the compact controls. The tab bar stays available on detail pages, the full player and lyrics as well as above the keyboard. A modal temporarily takes focus. Options expose a sleep timer and local file export. Lyrics follow the playback clock. Each line is measured at its active size so transitions preserve wrapping. The A control retains the chosen size, and LRC LIB opens the source menu and sample translation. Queue shows upcoming items and supports reordering and selection.

## Running the demo

```powershell
flutter pub get
flutter run --dart-define=REVOLVIX_UI_PREVIEW=true
flutter build apk --debug --dart-define=REVOLVIX_UI_PREVIEW=true
```

The demo imports 12 original short audio fixtures with embedded covers and timed sample lyrics into an isolated library on first launch.

## Component locations

- `lib/design_system/music_theme.dart` contains type, spacing, color, radius and motion tokens. `music_components.dart` contains SectionHeader, SongRow, ArtistCircle, CoverCard, SnapShelf, NavBar, LikeButton and MusicDetailPage. Each shelf owns its saved scroll position.
- `lib/design_system/liquid_glass.dart` contains the glass surfaces, GlassSheet and artwork. `launch_icon.dart` draws the mark on desktop. Android shares its high-density drawable between the system and Flutter launch views.
- `lib/app/library_shell.dart` handles navigation and collections. `music_preview.dart`, `music_search.dart` and `music_settings.dart` supply the isolated demo, categories, SettingRow and Toggle.
- `lib/features/playback/player_view.dart` contains MiniPlayer, PlayerScreen and QueueSheet. `lib/features/lyrics/lyrics_sheet.dart` contains LyricsView. Android speech input and document export use `MusicInteractionBridge.kt`.
