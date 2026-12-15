import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_lyric/flutter_lyric.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:revolvix/app/library_shell.dart';
import 'package:revolvix/design_system/liquid_glass.dart';
import 'package:revolvix/features/library/local_library.dart';
import 'package:revolvix/features/playback/playback_controller.dart';
import 'package:revolvix/features/playback/player_view.dart';

import 'local_library_test.dart' show testWave;

class _FakeAudioPlayer implements AudioPlayer {
  final _stateController = StreamController<PlayerState>.broadcast();
  final _indexController = StreamController<int?>.broadcast();
  final _durationController = StreamController<Duration?>.broadcast();
  final _positionController = StreamController<Duration>.broadcast();
  final _shuffleController = StreamController<bool>.broadcast();
  final _loopController = StreamController<LoopMode>.broadcast();
  final _speedController = StreamController<double>.broadcast();
  final _volumeController = StreamController<double>.broadcast();
  final _errorController = StreamController<PlayerException>.broadcast();

  int? _currentIndex;
  int _sourceCount = 0;
  bool _playing = false;
  final ProcessingState _processingState = ProcessingState.ready;
  final Duration _duration = const Duration(seconds: 10);
  Duration _position = Duration.zero;
  bool _shuffle = false;
  LoopMode _loop = LoopMode.off;
  double _speed = 1.0;
  double _volume = 1.0;

  @override
  Stream<PlayerState> get playerStateStream => _stateController.stream;
  @override
  Stream<int?> get currentIndexStream => _indexController.stream;
  @override
  Stream<Duration?> get durationStream => _durationController.stream;
  @override
  Stream<Duration> get positionStream => _positionController.stream;
  @override
  Stream<bool> get shuffleModeEnabledStream => _shuffleController.stream;
  @override
  Stream<LoopMode> get loopModeStream => _loopController.stream;
  @override
  Stream<double> get speedStream => _speedController.stream;
  @override
  Stream<double> get volumeStream => _volumeController.stream;
  @override
  Stream<PlayerException> get errorStream => _errorController.stream;

  @override
  int? get currentIndex => _currentIndex;
  @override
  bool get playing => _playing;
  @override
  ProcessingState get processingState => _processingState;
  @override
  Duration? get duration => _duration;
  @override
  Duration get position => _position;
  @override
  bool get shuffleModeEnabled => _shuffle;
  @override
  LoopMode get loopMode => _loop;
  @override
  double get speed => _speed;
  @override
  double get volume => _volume;
  @override
  bool get hasPrevious => (_currentIndex ?? 0) > 0;
  @override
  bool get hasNext => (_currentIndex ?? 0) + 1 < _sourceCount;

  @override
  Future<Duration?> setAudioSources(
    List<AudioSource> children, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
    ShuffleOrder? shuffleOrder,
  }) async {
    _sourceCount = children.length;
    _currentIndex = initialIndex ?? 0;
    _position = initialPosition ?? Duration.zero;
    _indexController.add(_currentIndex);
    _durationController.add(_duration);
    _positionController.add(_position);
    return _duration;
  }

  @override
  Future<void> play() async {
    _playing = true;
    _stateController.add(PlayerState(_playing, _processingState));
  }

  @override
  Future<void> pause() async {
    _playing = false;
    _stateController.add(PlayerState(_playing, _processingState));
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    if (index != null) {
      _currentIndex = index;
      _indexController.add(_currentIndex);
    }
    _position = position ?? Duration.zero;
    _positionController.add(_position);
  }

  @override
  Future<void> seekToNext() async {
    if (hasNext) await seek(Duration.zero, index: (_currentIndex ?? 0) + 1);
  }

  @override
  Future<void> seekToPrevious() async {
    if (hasPrevious) await seek(Duration.zero, index: (_currentIndex ?? 0) - 1);
  }

  @override
  Future<void> setShuffleModeEnabled(bool enabled) async {
    _shuffle = enabled;
    _shuffleController.add(enabled);
  }

  @override
  Future<void> shuffle() async {}

  @override
  Future<void> setLoopMode(LoopMode mode) async {
    _loop = mode;
    _loopController.add(mode);
  }

  @override
  Future<void> setSpeed(double speed) async {
    _speed = speed;
    _speedController.add(speed);
  }

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume;
    _volumeController.add(volume);
  }

  @override
  Future<void> dispose() async {
    await _stateController.close();
    await _indexController.close();
    await _durationController.close();
    await _positionController.close();
    await _shuffleController.close();
    await _loopController.close();
    await _speedController.close();
    await _volumeController.close();
    await _errorController.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('restoring a checkpoint loads the queue paused and keeps guest history private', () async {
    final root = await Directory.systemTemp.createTemp('revolvix-returning-');
    addTearDown(() => root.delete(recursive: true));
    final library = await LocalLibrary.open(root);
    addTearDown(library.close);
    final source = File('${root.path}/Session.wav');
    await source.writeAsBytes(testWave());
    await library.importFiles([XFile(source.path)]);
    final tracks = library.tracks();
    final playback = PlaybackController(library, player: _FakeAudioPlayer());
    addTearDown(playback.dispose);
    final saved = <Duration>[];
    playback.onCheckpoint = (_, position) => saved.add(position);
    const position = Duration(milliseconds: 420);
    await playback.playTracks(tracks, 0, position: position, autoplay: false);
    await Future<void>.delayed(Duration.zero);
    expect(playback.current?.id, tracks.first.id);
    expect(playback.player.position, position);
    expect(playback.playing, isFalse);
    playback.checkpoint();
    expect(saved, isEmpty);
    const seek = Duration(milliseconds: 670);
    await playback.seek(seek);
    expect(saved.last, seek);
    expect(library.resumePoint(), isNull);
  });

  testWidgets('Settings switches between black and cream surfaces', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(380, 800);
    addTearDown(tester.view.reset);
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('revolvix-theme-'),
    ))!;
    addTearDown(() => root.delete(recursive: true));
    final library = (await tester.runAsync(() => LocalLibrary.open(root)))!;
    addTearDown(library.close);
    final playback = PlaybackController(library, player: _FakeAudioPlayer());
    addTearDown(playback.dispose);
    var dark = true;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (_, update) => MaterialApp(
          theme: revolvixTheme(Brightness.light),
          darkTheme: revolvixTheme(Brightness.dark),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          home: LibraryShell(
            library: library,
            playback: playback,
            onDarkModeChanged: (value) => update(() => dark = value),
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final toggle = find.text('Dark mode');
    await tester.ensureVisible(toggle);
    for (final expected in [const Color(0xfffff7e5), canvasColor]) {
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(Theme.of(tester.element(toggle)).colorScheme.surface, expected);
    }
  });

  testWidgets('mobile navigation finds and likes imported audio', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(380, 800);
    addTearDown(tester.view.reset);
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('revolvix-widget-'),
    ))!;
    addTearDown(() => root.delete(recursive: true));
    final library = (await tester.runAsync(() => LocalLibrary.open(root)))!;
    addTearDown(library.close);
    await tester.runAsync(() async {
      final source = File('${root.path}/Studio take.wav');
      await source.writeAsBytes(testWave());
      await library.importFiles([XFile(source.path)]);
    });
    final playback = PlaybackController(library, player: _FakeAudioPlayer());
    addTearDown(playback.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: LibraryShell(library: library, playback: playback),
      ),
    );
    expect(find.text('Quick picks'), findsOneWidget);
    expect(find.text('Studio take'), findsOneWidget);
    await tester.tap(find.text('Liked'));
    await tester.pumpAndSettle();
    expect(find.text('Tracks you like appear here.'), findsOneWidget);
    await tester.ensureVisible(find.text('Recent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Recent'));
    await tester.pumpAndSettle();
    expect(find.text('Tracks you play appear here.'), findsOneWidget);
    await tester.ensureVisible(find.text('All'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(find.text('Studio take'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Offline'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'studio');
    await tester.pumpAndSettle();
    expect(find.text('Studio take'), findsOneWidget);
    await tester.tap(find.byTooltip('Like song'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 550));
    expect(library.setting('search-history:guest'), '["studio"]');
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.text('Recent searches'), findsOneWidget);
    await tester.tap(find.text('studio'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Liked songs'));
    await tester.pumpAndSettle();
    expect(find.text('Studio take'), findsOneWidget);
    expect(find.byTooltip('Remove from liked songs'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Library'));
    await tester.pumpAndSettle();
    expect(find.text('Songs'), findsOneWidget);
    await tester.ensureVisible(find.text('Playlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Playlists'));
    await tester.pumpAndSettle();
    expect(find.text('No playlists yet.'), findsOneWidget);
  });

  testWidgets('Now Playing renders actions, format label, and opens sheets', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('revolvix-player-widget-'),
    ))!;
    addTearDown(() => root.delete(recursive: true));
    final library = (await tester.runAsync(() => LocalLibrary.open(root)))!;
    addTearDown(library.close);
    await tester.runAsync(() async {
      final source = File('${root.path}/Amber.wav');
      await source.writeAsBytes(testWave());
      await library.importFiles([XFile(source.path)]);
    });
    final tracks = library.tracks();
    library.saveLyrics(
      tracks.single.id,
      '[00:00.00] Amber glow\n[00:02.00] Next line',
    );

    final playback = PlaybackController(library, player: _FakeAudioPlayer());
    addTearDown(playback.dispose);
    await tester.runAsync(() => playback.playTracks(tracks, 0));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlayerView(
            playback: playback,
            effects: false,
            library: library,
            isLikedTrack: (_) => true,
            onToggleLike: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Now Playing'), findsOneWidget);
    expect(find.text('Amber'), findsOneWidget);
    expect(find.text('WAV'), findsOneWidget);
    expect(find.byTooltip('Lyrics'), findsOneWidget);
    expect(find.byTooltip('Add to playlist'), findsOneWidget);
    expect(find.byTooltip('Playback queue'), findsOneWidget);
    expect(find.byTooltip('Audio controls'), findsOneWidget);

    await tester.tap(find.byTooltip('Lyrics'));
    await tester.pumpAndSettle();
    final controller = tester
        .widget<LyricView>(find.byType(LyricView))
        .controller;
    expect(controller.activeLine?.text.trim(), 'Amber glow');
    await playback.seek(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(controller.activeLine?.text.trim(), 'Next line');
  });

  testWidgets(
    'Now Playing Like button updates live when opened from LibraryShell',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('revolvix-shell-like-'),
      ))!;
      addTearDown(() => root.delete(recursive: true));
      final library = (await tester.runAsync(() => LocalLibrary.open(root)))!;
      addTearDown(library.close);
      await tester.runAsync(() async {
        final source = File('${root.path}/Amber.wav');
        await source.writeAsBytes(testWave());
        await library.importFiles([XFile(source.path)]);
      });

      final playback = PlaybackController(library, player: _FakeAudioPlayer());
      addTearDown(playback.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: LibraryShell(library: library, playback: playback),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Amber'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(PlaybackDock));
      await tester.pumpAndSettle();

      expect(find.text('Now Playing'), findsOneWidget);
      await tester.tap(find.byTooltip('Like song'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove from liked songs'), findsOneWidget);
    },
  );
}
