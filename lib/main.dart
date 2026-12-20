import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app/library_shell.dart';
import 'app/music_preview.dart';
import 'design_system/music_theme.dart';
import 'design_system/launch_icon.dart';
import 'design_system/liquid_glass.dart';
import 'features/library/local_library.dart';
import 'features/online/cloud_account.dart';
import 'features/online/cloud_transport.dart';
import 'features/online/sync_models.dart';
import 'features/online/library_sync.dart';
import 'features/playback/playback_controller.dart';
import 'features/playback/song_radio.dart';
import 'features/providers/online_search_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid) {
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(_musicSystemBars(Brightness.light));
  }
  runApp(const RevolvixApp());
}

SystemUiOverlayStyle _musicSystemBars(Brightness icons) => SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: icons,
  systemNavigationBarColor: Colors.transparent,
  systemNavigationBarIconBrightness: icons,
  systemNavigationBarContrastEnforced: false,
);

class RevolvixApp extends StatefulWidget {
  const RevolvixApp({super.key});

  @override
  State<RevolvixApp> createState() => _RevolvixAppState();
}

class _RevolvixAppState extends State<RevolvixApp> {
  bool _dark = true;
  bool _reduceMotion = false;
  bool _glassEnabled = true;
  GlassQuality _quality = GlassQuality.balanced;
  final _optics = GlassScope.load().catchError((Object _) => null);
  Future<void>? _audioInit;
  LocalLibrary? _library;
  PlaybackController? _playback;
  CloudAccount? _account;
  OnlineSearchController? _search;
  String? _owner;
  bool _changingProfile = false;
  bool _awaitingRestore = false;
  int _historyRequest = 0;
  String? _savedQueue;

  Future<({CloudAccount? account, bool failed})>? _online;
  late Future<LocalLibrary> _boot = _openLibrary();
  final Future<ui.FragmentProgram?> _program = _loadShader().catchError(
    (Object _) => null,
  );
  late final AppLifecycleListener _lifecycle;

  static Future<ui.FragmentProgram?> _loadShader() async {
    try {
      return await ui.FragmentProgram.fromAsset('shaders/ambient.frag');
    } on Object {
      return null;
    }
  }

  Future<LocalLibrary> _openLibrary() async {
    if (Platform.isAndroid) {
      try {
        await (_audioInit ??= JustAudioBackground.init(
          androidNotificationChannelId: 'com.revolvix.music.playback',
          androidNotificationChannelName: 'Music playback',
          androidNotificationOngoing: true,
        ));
      } on Exception {
        _audioInit = null;
        rethrow;
      }
    }
    final support = await getApplicationSupportDirectory();
    final library = await LocalLibrary.open(
      Directory(
        p.join(support.path, musicPreview ? 'music-preview' : 'library'),
      ),
    );
    if (!mounted) {
      library.close();
      throw StateError('Application closed before the library opened.');
    }
    try {
      _playback = PlaybackController(library);
      _library = library;
      if (musicPreview) {
        final tracks = library.tracks();
        if (tracks.isNotEmpty) {
          unawaited(_playback!.playTracks(tracks, 0, autoplay: false));
        }
      }
      setState(() {
        _dark = library.setting('theme') != 'light';
        _reduceMotion = library.setting('reduce-motion') == 'on';
        _glassEnabled = library.setting('effects') != 'off';
        _quality = GlassQuality.fromSetting(library.setting('glass-quality'));
      });
      _search = OnlineSearchController();
      _playback!.radioSource = SongRadio(library, _search!).mix;
      if (!musicPreview) {
        unawaited(_search!.loadSavedServer());
        _online = _openOnline(support);
      }
      return library;
    } catch (_) {
      library.close();
      rethrow;
    }
  }

  Future<({CloudAccount? account, bool failed})> _openOnline(
    Directory root,
  ) async {
    try {
      final config = CloudConfiguration.fromBuild();
      if (config == null) return (account: null, failed: false);
      final account = await CloudAccount.open(config, root);
      if (!mounted) {
        account.dispose();
        return (account: null, failed: false);
      }
      _account = account;
      account.beforeSignOut = _playback!.pauseForSignOut;
      account.sync.addListener(_accountPlaybackChanged);
      _accountPlaybackChanged();
      final state = WidgetsBinding.instance.lifecycleState;
      account.sync.setForeground(
        state == null || state == AppLifecycleState.resumed,
      );
      return (account: account, failed: false);
    } on Object {
      return (account: null, failed: true);
    }
  }

  void _accountPlaybackChanged() {
    final sync = _account!.sync;
    final owner = sync.owner;
    if (_owner != owner) {
      _owner = owner;
      _historyRequest++;
      _changingProfile = true;
      _awaitingRestore = owner != null;
      _savedQueue = null;
      unawaited(_prepareProfile(owner));
      return;
    }
    if (_changingProfile ||
        !_awaitingRestore ||
        ![
          SyncStatus.upToDate,
          SyncStatus.offline,
          SyncStatus.conflict,
          SyncStatus.unavailable,
        ].contains(sync.status)) {
      return;
    }
    _awaitingRestore = false;
    final point = sync.history.firstOrNull;
    if (point != null && !_playback!.hasTrack && !_playback!.busy) {
      unawaited(_resumeHistory(point, autoplay: false));
    }
  }

  Future<void> _prepareProfile(String? owner) async {
    final playback = _playback!;
    final generation = _historyRequest;
    await playback.resetProfile();
    if (!mounted || generation != _historyRequest) return;
    _changingProfile = false;
    if (owner != null) {
      playback.onCheckpoint = (track, position) {
        if (_owner != owner) return;
        // Serialize only local track IDs — remote catalog entries are in-session only.
        final queueIds = jsonEncode(
          playback.queue
              .whereType<LocalQueueEntry>()
              .map((e) => e.track.id)
              .toList(),
        );
        if (_savedQueue != queueIds) {
          _account!.sync.saveQueue(queueIds);
          _savedQueue = queueIds;
        }
        _account!.sync.saveCheckpoint(track, position);
      };
    }
    _accountPlaybackChanged();
  }

  Future<bool> _resumeHistory(CloudResume point, {bool autoplay = true}) async {
    if (_owner == null || _changingProfile) return false;
    final request = ++_historyRequest;
    final playback = _playback!;
    final library = _library!;
    final tracks = library.tracks();
    final key = point.track.key;
    final index = tracks.indexWhere((track) => track.id == key);
    if (index >= 0) {
      var queue = tracks;
      final saved = _account!.sync.savedQueue;
      if (saved != null) {
        final byId = {for (final track in tracks) track.id: track};
        final ids = jsonDecode(saved) as List;
        if (ids.contains(key)) queue = [for (final id in ids) ?byId[id]];
      }
      await playback.playTracks(
        queue,
        queue.indexWhere((track) => track.id == key),
        position: point.position,
        autoplay: autoplay,
      );
    } else if (key.contains(':')) {
      try {
        final item = await _search!.findHistoryItem(
          key,
          point.track.title,
          point.track.artist,
        );
        if (item == null || !mounted || request != _historyRequest) {
          return false;
        }
        final source = await _search!.resolveItem(item, const []);
        if (!mounted ||
            request != _historyRequest ||
            !source.isPlayable ||
            (!autoplay && (playback.hasTrack || playback.busy))) {
          return false;
        }
        await playback.playCatalogItem(
          item,
          source,
          position: point.position,
          autoplay: autoplay,
        );
      } on Exception {
        return false;
      }
    } else {
      return false;
    }
    return mounted &&
        request == _historyRequest &&
        (playback.current?.id ?? playback.remoteCurrent?.historyKey) == key &&
        playback.error == null;
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed) _playback?.checkpoint();
        _account?.sync.setForeground(state == AppLifecycleState.resumed);
      },
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'REVOLVIX',
    debugShowCheckedModeBanner: false,
    theme: revolvixTheme(Brightness.light),
    darkTheme: revolvixTheme(Brightness.dark),
    themeMode: _dark ? ThemeMode.dark : ThemeMode.light,
    builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
      value: _musicSystemBars(_dark ? Brightness.light : Brightness.dark),
      child: FutureBuilder<ui.FragmentProgram?>(
        future: _optics,
        builder: (_, snapshot) => GlassScope(
          quality: _quality,
          enabled: _glassEnabled,
          program: snapshot.data,
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations:
                  _reduceMotion || MediaQuery.disableAnimationsOf(context),
            ),
            child: child!,
          ),
        ),
      ),
    ),
    home: FutureBuilder<LocalLibrary>(
      future: _boot,
      builder: (context, snapshot) {
        if (snapshot.data case final library?) {
          return TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : MusicTheme.motion,
            builder: (context, opacity, child) => Stack(
              fit: StackFit.expand,
              children: [
                child!,
                if (opacity < 1)
                  IgnorePointer(
                    child: Opacity(
                      opacity: 1 - opacity,
                      child: const ColoredBox(
                        color: MusicTheme.slate,
                        child: Center(child: LaunchIcon()),
                      ),
                    ),
                  ),
              ],
            ),
            child: FutureBuilder<ui.FragmentProgram?>(
              future: _program,
              builder: (context, shader) => FutureBuilder(
                future: _online,
                builder: (context, online) => LibraryShell(
                  library: library,
                  onResumeHistory: _resumeHistory,
                  onReduceMotionChanged: (value) =>
                      setState(() => _reduceMotion = value),
                  onGlassChanged: (enabled, quality) => setState(() {
                    _glassEnabled = enabled;
                    _quality = quality;
                  }),
                  onDarkModeChanged: (value) {
                    library.saveSetting('theme', value ? 'dark' : 'light');
                    setState(() => _dark = value);
                  },
                  playback: _playback!,
                  program: shader.data,
                  account: online.data?.account,
                  accountConfigurationError: online.data?.failed ?? false,
                  search: _search,
                  preview: musicPreview,
                ),
              ),
            ),
          );
        }
        return Scaffold(
          backgroundColor: MusicTheme.slate,
          body: Center(
            child: snapshot.hasError
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Could not open your music library.',
                        style: TextStyle(color: Colors.white),
                      ),
                      TextButton(
                        onPressed: () => setState(() => _boot = _openLibrary()),
                        child: const Text('Retry'),
                      ),
                    ],
                  )
                : Semantics(
                    label: 'Opening your library',
                    child: const LaunchIcon(),
                  ),
          ),
        );
      },
    ),
  );

  @override
  void dispose() {
    _lifecycle.dispose();
    _playback?.checkpoint();

    _account?.sync.removeListener(_accountPlaybackChanged);
    _search?.dispose();
    _playback?.dispose();
    _account?.dispose();
    _library?.close();
    super.dispose();
  }
}
