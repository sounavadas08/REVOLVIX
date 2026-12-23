import 'dart:async';
import 'dart:io';

import 'package:revolvix/app/desktop_playlist.dart';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_lyric/flutter_lyric.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:revolvix/app/library_shell.dart';
import 'package:revolvix/design_system/liquid_glass.dart';
import 'package:revolvix/design_system/music_components.dart';
import 'package:revolvix/design_system/music_motion.dart';
import 'package:revolvix/features/library/local_library.dart';
import 'package:revolvix/features/online/cloud_account.dart';
import 'package:revolvix/features/online/library_sync.dart';
import 'package:revolvix/features/online/remote_playback.dart';
import 'package:revolvix/features/online/sync_models.dart';
import 'package:revolvix/features/playback/playback_controller.dart';
import 'package:revolvix/features/playback/player_view.dart';
import 'package:revolvix/features/playback/song_radio.dart';
import 'package:revolvix/features/providers/jiosaavn_metadata_provider.dart';
import 'package:revolvix/features/providers/online_search_controller.dart';
import 'package:revolvix/features/providers/provider_contracts.dart';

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
  ProcessingState _processingState = ProcessingState.ready;
  void finish() {
    _processingState = ProcessingState.completed;
    _stateController.add(PlayerState(_playing, _processingState));
  }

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
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) => setAudioSources(
    [audioSource],
    preload: preload,
    initialIndex: initialIndex,
    initialPosition: initialPosition,
  );

  @override
  Future<Duration?> setAudioSources(
    List<AudioSource> children, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
    ShuffleOrder? shuffleOrder,
  }) async {
    _processingState = ProcessingState.ready;
    _sourceCount = children.length;
    _currentIndex = initialIndex ?? 0;
    _position = initialPosition ?? Duration.zero;
    _indexController.add(_currentIndex);
    _durationController.add(_duration);
    _positionController.add(_position);
    return _duration;
  }

  @override
  Future<void> addAudioSource(AudioSource source) async {
    _sourceCount++;
  }

  @override
  Future<void> insertAudioSource(int index, AudioSource source) async {
    _sourceCount++;
  }

  @override
  Future<void> removeAudioSourceAt(int index) async {
    _sourceCount--;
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

class _PlaylistProvider extends JioSaavnMetadataProvider {
  @override
  Future<Map<String, List<SaavnCollection>>> browseHome() async {
    homeLoads++;
    return {};
  }

  int homeLoads = 0;

  @override
  Future<Map<String, String>> covers(List<String> ids) async => {
    for (final id in ids) id: 'https://example.org/$id.jpg',
  };

  @override
  Future<List<SaavnCollection>> searchPlaylists(String query) async => [
    SaavnCollection(
      id: '42',
      kind: 'playlist',
      title: '$query Mix',
      page: Uri.parse('https://www.jiosaavn.com/featured/rain/abc'),
    ),
  ];

  @override
  Future<List<CatalogItem>> collectionTracks(
    SaavnCollection collection,
  ) async => [
    CatalogItem(
      source: ProviderSource.jiosaavn,
      externalId: 'song',
      title: 'Song from ${collection.id}',
      artist: 'Guest',
    ),
  ];
}

class _EmptyAccount extends Fake implements CloudAccount {
  @override
  final sync = _EmptySync();
}

class _EmptySync extends Fake implements LibrarySync {
  @override
  String get owner => 'signed-in';
  @override
  bool get active => true;
  @override
  String get deviceId => 'fixture';
  @override
  SyncStatus get status => SyncStatus.waiting;
  @override
  List<CloudResume> get history => const [];
  @override
  List<TrackMetadata> get favorites => const [];
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}

void main() {
  test('History replay restores the same artwork as the history row', () async {
    final search = OnlineSearchController(jiosaavn: _PlaylistProvider());
    addTearDown(search.dispose);
    for (final key in ['jiosaavn:abc', 'youtube:xyz']) {
      final item = await search.findHistoryItem(key, 'Song', 'Artist');
      expect(
        item!.artworkUrl,
        key.startsWith('youtube:')
            ? 'https://i.ytimg.com/vi/xyz/hqdefault.jpg'
            : 'https://example.org/abc.jpg',
      );
      expect(search.historyCover(key), item.artworkUrl);
    }
  });

  testWidgets('Windows artwork moves only when live motion is allowed', (
    tester,
  ) async {
    Widget background({
      bool reduced = false,
      bool contrast = false,
      bool enabled = true,
      GlassQuality quality = GlassQuality.balanced,
    }) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(highContrast: contrast),
        child: GlassScope(
          quality: quality,
          enabled: true,
          program: null,
          child: AmbientArtworkBackground(
            artworkPath: 'assets/branding/revolvix_mark.png',
            effects: enabled,
            reduceMotion: reduced,
          ),
        ),
      ),
    );
    final wash = find.descendant(
      of: find.byType(AmbientArtworkBackground),
      matching: find.byType(FractionalTranslation),
    );
    await tester.pumpWidget(background());
    final start = tester.widget<FractionalTranslation>(wash).translation;
    await tester.pump(const Duration(seconds: 5));
    expect(
      tester.widget<FractionalTranslation>(wash).translation,
      isNot(start),
    );
    for (final still in [
      background(reduced: true),
      background(contrast: true),
      background(quality: GlassQuality.performance),
      background(enabled: false),
    ]) {
      await tester.pumpWidget(still);
      expect(wash, findsNothing);
    }
  }, skip: !Platform.isWindows);

  testWidgets(
    'Windows shell keeps playback across library, search and panels',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1366, 820);
      addTearDown(tester.view.reset);
      final root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('revolvix-desktop-'),
      ))!;
      addTearDown(() => root.delete(recursive: true));
      final library = (await tester.runAsync(() => LocalLibrary.open(root)))!;
      addTearDown(library.close);
      await tester.runAsync(() async {
        final file = File('${root.path}/Night Drive.wav');
        await file.writeAsBytes(testWave());
        await library.importFiles([XFile(file.path)]);
      });
      final track = library.tracks().single;
      library.saveLyrics(
        track.id,
        '[00:00.00]One\n[00:01.00]Two\n[00:02.00]Three',
      );
      final list = library.createPlaylist('Road Songs');
      library.addTrackToPlaylist(list.id, track.id);
      final parsed = parseDesktopPlaylist(
        'List.m3u8',
        '#EXTM3U\n#PLAYLIST:Travel\nNight Drive.wav\nmissing.wav',
        library.tracks(),
      );
      expect(parsed.name, 'Travel');
      expect(parsed.tracks.single.id, track.id);
      expect(parsed.skipped, 1);
      expect(
        parseDesktopPlaylist(
          'List.json',
          '{"trackIds":["${track.id}"]}',
          library.tracks(),
        ).tracks.single.id,
        track.id,
      );
      final playback = PlaybackController(library, player: _FakeAudioPlayer());
      addTearDown(playback.dispose);
      final search = OnlineSearchController(jiosaavn: _PlaylistProvider());
      addTearDown(search.dispose);
      Future<void> frame() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pump();
      }

      await tester.pumpWidget(
        MaterialApp(
          theme: revolvixTheme(Brightness.dark),
          home: LibraryShell(
            library: library,
            playback: playback,
            search: search,
          ),
        ),
      );
      await frame();
      expect(find.text('Made For You'), findsOneWidget);
      Future<void> tap(Finder f) async {
        await tester.tap(f.first);
        await frame();
      }

      await tap(find.text('EQ'));
      await tap(find.text('Vocal'));
      await tap(find.text('Save preset'));
      expect(library.setting('desktop-eq-profile'), '[-2,1,5,4,1,0]');
      await tap(find.text('Your Library'));
      await tap(find.text('Songs (1)'));
      await tap(find.text('Night Drive'));
      for (var i = 0; i < 20 && playback.busy; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await frame();
      expect(playback.activeId, track.id);
      await tap(find.byTooltip('Playback queue'));
      expect(find.text('Queue'), findsOneWidget);

      await tap(find.byTooltip('Close panel'));
      await tap(find.byTooltip('Lyrics'));
      double blur() => tester
          .widget<LyricView>(find.byType(LyricView))
          .preset!
          .distanceBlur
          .sigmaPerLine;
      expect(blur(), greaterThan(0));
      expect(find.byType(AmbientArtworkBackground), findsOneWidget);
      await tap(find.byTooltip('Close panel'));
      await tap(find.byTooltip('Expand Now Playing'));
      expect(find.byType(PlayerScreen), findsOneWidget);
      await tap(find.text('Lyrics'));
      expect(blur(), greaterThan(0));
      await tap(find.byTooltip('Close Now Playing'));
      await tap(find.text('Search'));
      expect(find.byType(TextField), findsOneWidget);
      final field = find.byType(TextField);
      void checkCenter() {
        expect(
          tester.getCenter(find.byType(EditableText)).dy,
          closeTo(tester.getCenter(field).dy, 1),
        );
      }

      checkCenter();
      await tester.enterText(field, 'Night');
      await tester.pump();
      checkCenter();
      expect(find.text('Offline library'), findsNothing);
      await tap(find.text('Offline'));
      expect(find.text('Offline library'), findsOneWidget);
      await tap(find.byTooltip('Clear search'));
      await tap(find.byTooltip('Back'));
      expect(find.text('Songs (1)'), findsOneWidget);
      await tap(find.byTooltip('Forward'));
      expect(find.text('Browse categories'), findsOneWidget);
      await tap(find.text('Road Songs'));
      expect(find.byTooltip('Rename playlist'), findsOneWidget);
      await tap(find.text('Settings'));
      expect(find.text('Keyboard Shortcuts'), findsOneWidget);
      for (final label in ['Blur unfocused lyrics', 'Live Background']) {
        await tester.ensureVisible(find.text(label));
        await tap(find.text(label));
      }
      await tap(find.byTooltip('Lyrics'));
      expect(blur(), 0);
      expect(find.byType(AmbientArtworkBackground), findsNothing);
      await tap(find.byTooltip('Close panel'));
      tester.view.physicalSize = const Size(780, 590);
      await frame();
      await tap(find.byTooltip('Audio controls'));
      expect(find.text('Sleep timer'), findsOneWidget);
      await tap(find.byTooltip('Close panel'));
      await tap(find.text('Liked Songs'));
      await tap(find.text('Home'));
      expect(playback.activeId, track.id);
      expect(tester.takeException(), isNull);
    },
    skip: !Platform.isWindows,
  );

  testWidgets('Jump back in keeps guest plays out of empty account history', (
    tester,
  ) async {
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('revolvix-jump-'),
    ))!;
    addTearDown(() => root.delete(recursive: true));
    final library = (await tester.runAsync(() => LocalLibrary.open(root)))!;
    addTearDown(library.close);
    library.saveSetting(
      'guest-recent-saavn',
      '[{"id":"fixture","title":"Guest track","artist":"Artist","album":""}]',
    );
    final playback = PlaybackController(library, player: _FakeAudioPlayer());
    addTearDown(playback.dispose);
    final search = OnlineSearchController(jiosaavn: _PlaylistProvider());
    addTearDown(search.dispose);
    Widget home(CloudAccount? account) => MaterialApp(
      home: LibraryShell(
        library: library,
        playback: playback,
        search: search,
        account: account,
      ),
    );
    await tester.pumpWidget(home(null));
    await tester.pumpAndSettle();
    expect(find.text('Guest track'), findsWidgets);
    await tester.pumpWidget(home(_EmptyAccount()));
    await tester.pumpAndSettle();
    expect(find.text('Jump back in'), findsOneWidget);
    expect(find.text('Guest track'), findsNothing);
  });

  testWidgets('Home refreshes and back from Library returns Home before exit', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 905);
    addTearDown(tester.view.reset);
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('revolvix-back-'),
    ))!;
    addTearDown(() => root.delete(recursive: true));
    final library = (await tester.runAsync(() => LocalLibrary.open(root)))!;
    addTearDown(library.close);
    final playback = PlaybackController(library, player: _FakeAudioPlayer());
    addTearDown(playback.dispose);
    final provider = _PlaylistProvider();
    final search = OnlineSearchController(jiosaavn: provider);
    addTearDown(search.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: LibraryShell(
          library: library,
          playback: playback,
          search: search,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Retry JioSaavn'),
      300,
      scrollable: find
          .descendant(
            of: find.byKey(const PageStorageKey('mobile-home')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    final count = provider.homeLoads;
    await tester.tap(find.text('Retry JioSaavn'));
    await tester.pumpAndSettle();
    expect(provider.homeLoads, greaterThan(count));
    await tester.tap(find.bySemanticsLabel('Library'));
    await tester.pumpAndSettle();
    expect(find.text('Spotify playlist links'), findsOneWidget);
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.byKey(const PageStorageKey('mobile-home')), findsOneWidget);
    expect(find.text('Spotify playlist links'), findsNothing);
    expect(await tester.binding.handlePopRoute(), isFalse);
  });
  testWidgets('Playlist search opens JioSaavn tracks without song matches', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 905);
    addTearDown(tester.view.reset);
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('revolvix-search-'),
    ))!;
    addTearDown(() => root.delete(recursive: true));
    final library = (await tester.runAsync(() => LocalLibrary.open(root)))!;
    addTearDown(library.close);
    final playback = PlaybackController(library, player: _FakeAudioPlayer());
    addTearDown(playback.dispose);
    final search = OnlineSearchController(jiosaavn: _PlaylistProvider());
    addTearDown(search.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: LibraryShell(
          library: library,
          playback: playback,
          search: search,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Playlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Playlists'));
    await tester.enterText(find.byType(TextField), 'Rain');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rain Mix'));
    await tester.pumpAndSettle();
    expect(find.text('Song from 42'), findsOneWidget);
  });

  group('playlist playback', () {
    late Directory root;
    late LocalLibrary library;
    late PlaybackController playback;
    CatalogItem song(String id) => CatalogItem(
      source: ProviderSource.jiosaavn,
      externalId: id,
      title: id,
      artist: 'Fixture',
      streamable: true,
    );
    Future<ResolvedPlayback> resolve(CatalogItem item) async =>
        ResolvedPlayback(
          uri: Uri.parse('https://example.invalid/${item.externalId}.m4a'),
        );
    setUp(() async {
      root = await Directory.systemTemp.createTemp('revolvix-playlist-');
      library = await LocalLibrary.open(root);
      playback = PlaybackController(library, player: _FakeAudioPlayer());
    });
    tearDown(() async {
      playback.dispose();
      library.close();
      await root.delete(recursive: true);
    });
    test(
      'autoplay waits until the last track, excludes the queue and starts once',
      () async {
        final engine = playback.player as _FakeAudioPlayer;
        var mixes = 0;
        playback.radioSource = (seed, excluded) async {
          mixes++;
          expect(excluded, containsAll(['jiosaavn:a', 'jiosaavn:b']));
          final item = song('c');
          return [RemoteQueueEntry(item, await resolve(item))];
        };
        await playback.playCatalogPlaylist(
          [song('a'), song('b')],
          0,
          playlistId: 'A',
          resolve: resolve,
        );
        expect(await playback.startRadio(automatic: true), isFalse);
        await playback.next();
        await Future<void>.delayed(Duration.zero);
        engine.finish();
        engine.finish();
        await Future<void>.delayed(Duration.zero);
        expect(mixes, 1);
        expect(playback.activeId, 'jiosaavn:c');
        library.saveSetting('autoplay-radio', 'off');
        engine.finish();
        await Future<void>.delayed(Duration.zero);
        expect(mixes, 1);
      },
    );
    test('local radio uses matching genre tags and omits the seed', () async {
      final catalog = OnlineSearchController();
      addTearDown(catalog.dispose);
      for (final (name, frequency, genre) in [
        ('seed', 440, 'Jazz'),
        ('match', 550, 'jazz'),
        ('other', 660, 'Rock'),
      ]) {
        final file = File('${root.path}/$name.wav');
        await file.writeAsBytes(testWave(frequency: frequency));
        await library.importFiles([XFile(file.path)], genre: genre);
      }
      final seed = library.tracks().singleWhere((t) => t.title == 'seed');
      final mix = await SongRadio(
        library,
        catalog,
      ).mix(LocalQueueEntry(seed), {seed.id});
      expect(mix.single.title, 'match');
    });
    test('guest history saves card metadata without stream URLs', () async {
      await playback.playCatalogItem(song('a'), await resolve(song('a')));
      expect(playback.guestRecent.single.title, 'a');
      expect(
        library.setting('guest-recent-saavn'),
        isNot(contains('example.invalid')),
      );
      playback.onCheckpoint = (_, _) {};
      await playback.playCatalogItem(song('b'), await resolve(song('b')));
      expect(playback.guestRecent.single.title, 'a');
    });
    test('radio cannot replace a new selection', () async {
      final pending = Completer<List<QueueEntry>>();
      playback.radioSource = (_, _) => pending.future;
      await playback.playCatalogItem(song('a'), await resolve(song('a')));
      final request = playback.startRadio();
      await playback.playCatalogItem(song('b'), await resolve(song('b')));
      pending.complete([RemoteQueueEntry(song('c'), await resolve(song('c')))]);
      expect(await request, isFalse);
      expect(playback.activeId, 'jiosaavn:b');
    });
    test('remote control applies pause only to its original track', () async {
      await playback.playCatalogItem(song('a'), await resolve(song('a')));
      final received = Completer<void>();
      var calls = 0;
      final publisher = PlaybackPublisher(playback, (action, data) async {
        expect(action, 'publish');
        expect(data['title'], 'a');
        if (calls++ == 0) return {'command': 'pause'};
        expect(data['playing'], isFalse);
        received.complete();
        return {};
      });
      addTearDown(publisher.dispose);
      await received.future.timeout(const Duration(seconds: 2));
      expect(playback.playing, isFalse);
    });
    test(
      'selected song queues the complete collection in order and advances',
      () async {
        await playback.playCatalogPlaylist(
          [song('one'), song('two'), song('three')],
          1,
          playlistId: 'A',
          resolve: resolve,
        );
        expect(playback.queue.map((e) => e.id), [
          'jiosaavn:one',
          'jiosaavn:two',
          'jiosaavn:three',
        ]);
        expect(playback.index, 1);
        await playback.next();
        expect(playback.activeId, 'jiosaavn:three');
      },
    );
    test(
      'another playlist replaces the queue even when the song overlaps',
      () async {
        await playback.playCatalogPlaylist(
          [song('one'), song('two')],
          0,
          playlistId: 'A',
          resolve: resolve,
        );
        await playback.seek(const Duration(seconds: 5));
        await playback.playCatalogPlaylist(
          [song('one'), song('three')],
          0,
          playlistId: 'B',
          resolve: resolve,
        );
        expect(playback.queue.map((e) => e.id), [
          'jiosaavn:one',
          'jiosaavn:three',
        ]);
        expect(playback.activePlaylistId, 'B');
        expect(playback.player.position, Duration.zero);
        await playback.next();
        expect(playback.activeId, 'jiosaavn:three');
      },
    );
    test('a slow old playlist cannot replace a newer playlist', () async {
      final delayed = Completer<ResolvedPlayback>();
      final old = playback.playCatalogPlaylist(
        [song('old')],
        0,
        playlistId: 'old',
        resolve: (_) => delayed.future,
      );
      await playback.playCatalogPlaylist(
        [song('new')],
        0,
        playlistId: 'new',
        resolve: resolve,
      );
      delayed.complete(await resolve(song('old')));
      await old;
      expect(playback.activePlaylistId, 'new');
      expect(playback.queue.single.id, 'jiosaavn:new');
      expect(playback.loadingPlaylistId, isNull);
    });
    test(
      'unavailable neighbors are omitted without changing selected song',
      () async {
        final skipped = await playback.playCatalogPlaylist(
          [song('bad'), song('two'), song('three')],
          1,
          playlistId: 'A',
          resolve: (item) => item.externalId == 'bad'
              ? Future.value(const ResolvedPlayback())
              : resolve(item),
        );
        expect(skipped, 1);
        expect(playback.index, 0);
        expect(playback.activeId, 'jiosaavn:two');
        expect(playback.queue.length, 2);
      },
    );
    test('an unavailable selected song preserves existing playback', () async {
      await playback.playCatalogPlaylist(
        [song('one')],
        0,
        playlistId: 'A',
        resolve: resolve,
      );
      await playback.playCatalogPlaylist(
        [song('bad')],
        0,
        playlistId: 'B',
        resolve: (_) => Future.value(const ResolvedPlayback()),
      );
      expect(playback.activePlaylistId, 'A');
      expect(playback.queue.single.id, 'jiosaavn:one');
      expect(playback.error, isNotNull);
    });
  });

  test(
    'adding and removing a queued local song preserves the playing song',
    () async {
      final root = await Directory.systemTemp.createTemp('revolvix-queue-');
      final library = await LocalLibrary.open(root);
      final playback = PlaybackController(library, player: _FakeAudioPlayer());
      addTearDown(() async {
        playback.dispose();
        library.close();
        await root.delete(recursive: true);
      });
      final source = File('${root.path}/queue.wav');
      await source.writeAsBytes(testWave());
      await library.importFiles([XFile(source.path)]);
      final track = library.tracks().single;
      await playback.playTracks([track], 0);
      await playback.addToQueue(track);
      expect(playback.queue.length, 2);
      expect(playback.current?.id, track.id);
      await playback.removeFromQueue(1);
      expect(playback.queue.length, 1);
      expect(playback.current?.id, track.id);
      expect(playback.error, isNull);
    },
  );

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
    await tester.scrollUntilVisible(
      toggle,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    // The glass dock overlays the end of the scrollable viewport.
    await Scrollable.ensureVisible(tester.element(toggle), alignment: .5);
    await tester.pumpAndSettle();
    for (final expected in [const Color(0xfffff7e5), canvasColor]) {
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(Theme.of(tester.element(toggle)).colorScheme.surface, expected);
    }
    final quality = find.byType(DropdownButton<GlassQuality>);
    await Scrollable.ensureVisible(tester.element(quality), alignment: .5);
    await tester.pumpAndSettle();
    for (final mode in [GlassQuality.ultra, GlassQuality.performance]) {
      await tester.tap(quality);
      await tester.pumpAndSettle();
      await tester.tap(find.text(mode.label).last);
      await tester.pumpAndSettle();
      expect(library.setting('glass-quality'), mode.name);
    }
    final effects = find.text('Glass effects');
    await tester.scrollUntilVisible(
      effects,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(tester.element(effects), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Glass effects'));
    await tester.pumpAndSettle();
    expect(quality, findsNothing);
    expect(library.setting('effects'), 'off');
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
    expect(find.text('Jump back in'), findsOneWidget);
    expect(find.text('Liked Songs'), findsOneWidget);
    expect(find.text('Quick Picks'), findsOneWidget);
    expect(find.text('Studio take'), findsOneWidget);
    await tester.ensureVisible(find.text('Liked'));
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
    await tester.tap(find.bySemanticsLabel('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Offline'));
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
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.home_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Liked Songs'));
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

    await tester.tap(find.byTooltip('Track options'));
    await tester.pumpAndSettle();
    expect(find.text('Options'), findsOneWidget);
    expect(find.text('Sleep Timer'), findsOneWidget);
    await tester.tap(find.byTooltip('Close options'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Playback queue'));
    // The playing waveform loops until the transport pauses.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(MusicWave), findsOneWidget);
    await playback.toggle();
    await tester.pumpAndSettle();
    expect(find.text('Paused'), findsOneWidget);
    expect(find.byType(MusicWave), findsNothing);
    expect(
      find.descendant(
        of: find.byType(QueueSheet),
        matching: find.text('Amber'),
      ),
      findsOneWidget,
    );
    expect(find.text('Next Up'), findsOneWidget);
    await tester.tap(find.byTooltip('Close queue'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Lyrics'));
    await tester.pumpAndSettle();
    final controller = tester
        .widget<LyricView>(find.byType(LyricView))
        .controller;
    final preset = tester.widget<LyricView>(find.byType(LyricView)).preset!;
    expect(preset.textAlign, TextAlign.center);
    expect(preset.layoutMode, LyricLayoutMode.fixed);
    expect(preset.lineTransition.legacyScale, isFalse);
    expect(controller.activeLine?.text.trim(), 'Amber glow');
    await playback.seek(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(controller.activeLine?.text.trim(), 'Next line');
    expect(find.text('LRC LIB'), findsOneWidget);
    await tester.tap(find.byTooltip('Lyrics text size'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Large'));
    await tester.pumpAndSettle();
    expect(library.setting('lyrics-size'), 'Large');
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
      expect(find.text('Now Playing'), findsOneWidget);
      await tester.tap(find.byTooltip('Minimize Now Playing'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Library'), findsOneWidget);
      await tester.tap(find.byType(PlaybackDock));
      await tester.pumpAndSettle();
      expect(find.text('Now Playing'), findsOneWidget);
      await tester.tap(find.byTooltip('Like song'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove from liked songs'), findsOneWidget);
    },
  );

  testWidgets(
    'Guest likes store catalog metadata and the dock survives focused search',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 905);
      addTearDown(tester.view.reset);
      final root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('revolvix-guest-like-'),
      ))!;
      addTearDown(() => root.delete(recursive: true));
      final library = (await tester.runAsync(() => LocalLibrary.open(root)))!;
      addTearDown(library.close);
      final playback = PlaybackController(library, player: _FakeAudioPlayer());
      addTearDown(playback.dispose);
      const item = CatalogItem(
        source: ProviderSource.jiosaavn,
        externalId: 'abc',
        title: 'Daylight',
        artist: 'Leo',
        streamUrl: 'https://example.invalid/temporary',
        streamable: true,
      );
      await tester.runAsync(
        () => playback.playCatalogItem(
          item,
          ResolvedPlayback(uri: Uri.parse(item.streamUrl!)),
          autoplay: false,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: LibraryShell(library: library, playback: playback),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Open Now Playing'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Like song'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove from liked songs'), findsOneWidget);
      expect(library.setting('catalog-likes:guest'), contains('Daylight'));
      expect(
        library.setting('catalog-likes:guest'),
        isNot(contains('temporary')),
      );
      await tester.tap(find.bySemanticsLabel('Search'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField));
      tester.view.viewInsets = const FakeViewPadding(bottom: 340);
      await tester.pumpAndSettle();
      expect(find.text('Your Playlists'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(
        tester.getBottomRight(find.byTooltip('Open Now Playing')).dy,
        lessThan(565),
      );
      tester.view.resetViewInsets();
      await tester.tap(find.bySemanticsLabel('Home'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Liked Songs'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(MiniPlayer),
          matching: find.text('Daylight'),
        ),
        findsOneWidget,
      );
      expect(find.widgetWithText(ListTile, 'Daylight'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove from liked songs'));
      await tester.pumpAndSettle();
      expect(library.setting('catalog-likes:guest'), '[]');
    },
  );

  testWidgets(
    'The dock follows a loaded song through tabs, settings details and lyrics',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 905);
      addTearDown(tester.view.reset);
      final root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('revolvix-persistent-'),
      ))!;
      addTearDown(() => root.delete(recursive: true));
      final library = (await tester.runAsync(() => LocalLibrary.open(root)))!;
      addTearDown(library.close);
      await tester.runAsync(() async {
        final file = File('${root.path}/Sunset.wav');
        await file.writeAsBytes(testWave());
        await library.importFiles([XFile(file.path)]);
      });
      final track = library.tracks().single;
      library.saveLyrics(
        track.id,
        '[00:00.00] At sunset\n[00:03.00] Turn around',
      );
      final list = library.createPlaylist('Evenings');
      library.addTrackToPlaylist(list.id, track.id);
      final playback = PlaybackController(library, player: _FakeAudioPlayer());
      addTearDown(playback.dispose);
      await tester.runAsync(
        () => playback.playTracks([track], 0, autoplay: false),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: LibraryShell(
            library: library,
            playback: playback,
            preview: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      void expectDock() {
        expect(find.byType(NavBar), findsOneWidget);
        expect(find.byType(MiniPlayer), findsOneWidget);
      }

      Future<void> tap(Finder target) async {
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      expectDock();
      await tap(find.byTooltip('Play'));
      expect(playback.playing, isTrue);
      await tap(find.byTooltip('Open Now Playing'));
      expectDock();
      await tap(find.byTooltip('Lyrics'));
      expectDock();
      expect(find.text('LRC LIB'), findsOneWidget);
      await tap(find.byTooltip('Pause'));
      expect(playback.playing, isFalse);
      await tap(find.byTooltip('Lyrics text size'));
      await tap(find.text('Large'));
      expect(library.setting('lyrics-size'), 'Large');
      await tap(find.byTooltip('Open Now Playing'));
      expect(find.text('Now Playing'), findsOneWidget);
      await tap(find.byTooltip('Minimize Now Playing'));
      expectDock();
      await tap(find.bySemanticsLabel('Profile'));
      expectDock();
      expect(find.byTooltip('Minimize playback controls'), findsOneWidget);
      await tap(find.text('AutoMix'));
      expect(library.setting('preview-automix'), 'on');
      await tap(find.text('AutoMix Performance'));
      expectDock();
      await tap(find.text('Quality'));
      expect(library.setting('preview-automix-performance'), 'Quality');
      await tap(find.bySemanticsLabel('Library'));
      await tester.ensureVisible(find.text('Playlists'));
      await tester.pumpAndSettle();
      await tap(find.text('Playlists'));
      await tap(find.text('Evenings'));
      expectDock();
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Play playlist from beginning'));
        while (playback.busy) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
      });
      await tester.pumpAndSettle();
      expect(playback.playing, isTrue);
      await playback.seek(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      await tap(find.byTooltip('Pause playlist'));
      expect(playback.playing, isFalse);
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Play playlist from beginning'));
        while (playback.busy) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
      });
      await tester.pumpAndSettle();
      expect(playback.player.position, Duration.zero);
      expect(playback.index, 0);

      await tap(find.byTooltip('More options for Sunset'));
      await tap(find.text('Remove from this playlist'));
      expect(library.playlistTracks(list.id), isEmpty);
      expect(find.text('No tracks in this collection.'), findsOneWidget);
      await tap(find.byTooltip('Minimize playback controls'));
      expectDock();
      await tap(find.bySemanticsLabel('Search'));
      expectDock();
      await tester.drag(find.text('Chill & Relax'), const Offset(0, -610));
      await tester.pumpAndSettle();
      await tap(find.text('Gujarati'));
      expectDock();
      expect(find.text('Play 1 track'), findsOneWidget);
      await tap(find.byTooltip('Open Now Playing'));
      expect(find.text('Now Playing'), findsOneWidget);
      expectDock();
    },
  );
}
