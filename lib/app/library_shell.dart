import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:just_audio/just_audio.dart' show LoopMode;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:material_ui/material_ui.dart';

import '../design_system/liquid_glass.dart';
import '../design_system/music_components.dart';
import '../design_system/music_motion.dart';
import '../design_system/music_theme.dart';
import 'music_settings.dart';
import 'playlist_import.dart';
import 'music_preview.dart';
import 'music_search.dart';
import '../features/library/library_views.dart';
import '../features/library/local_library.dart';
import '../features/library/playlist_sheets.dart';
import '../features/library/top_filter_chips.dart';
import '../features/lyrics/lyrics_sheet.dart';
import '../features/online/account_page.dart';
import '../features/online/cloud_account.dart';
import '../features/online/library_sync.dart';
import '../features/online/remote_playback.dart';
import '../features/online/sync_models.dart';
import '../features/playback/playback_controller.dart';
import '../features/playback/player_view.dart';
import '../features/providers/media_server_page.dart';
import '../features/providers/online_search_controller.dart';
import '../features/providers/jiosaavn_metadata_provider.dart';
import '../features/providers/opensubsonic_provider.dart';
import '../features/providers/provider_contracts.dart';
import '../features/providers/recording_matcher.dart';

import 'desktop_playlist.dart';
import 'windows_equalizer.dart';

part 'windows_shell.dart';

enum _HomeFilter { all, energize, podcasts, liked, recent, playlists }

enum _Page {
  home('Home', Icons.home_outlined, Icons.home_rounded),
  search('Search', Icons.search_rounded, Icons.search_rounded),
  library('Library', Icons.library_music_outlined, Icons.library_music_rounded),
  liked('Liked songs', Icons.favorite_border_rounded, Icons.favorite_rounded),
  settings('Profile', Icons.person_outline_rounded, Icons.person_rounded);

  const _Page(this.label, this.icon, this.selected);
  final String label;
  final IconData icon;
  final IconData selected;
}

class LibraryShell extends StatefulWidget {
  const LibraryShell({
    super.key,
    required this.library,
    required this.playback,
    this.program,
    this.account,
    this.onDarkModeChanged,
    this.onGlassChanged,
    this.onReduceMotionChanged,
    this.onResumeHistory,
    this.accountConfigurationError = false,
    this.search,
    this.preview = false,
  });

  final LocalLibrary library;
  final PlaybackController playback;
  final ui.FragmentProgram? program;
  final CloudAccount? account;
  final Future<bool> Function(CloudResume)? onResumeHistory;
  final ValueChanged<bool>? onDarkModeChanged;
  final ValueChanged<bool>? onReduceMotionChanged;
  final void Function(bool, GlassQuality)? onGlassChanged;
  final bool accountConfigurationError;
  final OnlineSearchController? search;
  final bool preview;

  @override
  State<LibraryShell> createState() => _LibraryShellState();
}

class _LibraryShellState extends State<LibraryShell> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  bool _notificationsSeen = false;
  bool _previewSignedIn = true;
  final _libraryVersion = ValueNotifier<int>(0);
  final _back = <_DesktopLocation>[];
  final _forward = <_DesktopLocation>[];
  _DesktopShelf? _shelf;
  int _libraryTab = 0;
  int _genreIndex = 0;
  _DesktopPanel? _panel;
  double _previousVolume = 1;
  bool get _desktop => Platform.isWindows && !_mobile;
  void _updateDesktop(VoidCallback action) => setState(action);
  _Page _page = _Page.home;
  int _tabDirection = 1;
  SearchScope _searchScope = SearchScope.all;
  Timer? _searchDebounce;
  OnlineSearchController? _ownedSearch;
  late bool _effects = widget.library.setting('effects') != 'off';
  late GlassQuality _glassQuality = GlassQuality.fromSetting(
    widget.library.setting('glass-quality'),
  );
  late bool _reduceMotion = widget.library.setting('reduce-motion') == 'on';
  late List<LocalTrack> _tracks = widget.library.tracks();
  late Set<String> _likedIds = {
    for (final track in _tracks)
      if (track.liked) track.id,
  };
  int _snapshotVersion = -1;
  bool _snapshotSignedIn = false;
  String? _playbackSnapshotKey;
  List<LocalTrack> _cachedRecent = const [];
  List<LocalArtist> _cachedArtists = const [];
  List<LocalAlbum> _cachedAlbums = const [];
  List<LocalPlaylist> _cachedPlaylists = const [];
  Map<String, List<LocalTrack>> _cachedGenres = const {};
  ResumePoint? _cachedResume;
  bool _importing = false;
  final _expandedDock = ValueNotifier(false);
  bool _playerOpen = false;
  _HomeFilter _homeFilter = _HomeFilter.all;
  String? _resolvingKey;
  int _playRequest = 0;

  PlaybackController get playback => widget.playback;
  LocalLibrary get library => widget.library;
  LibrarySync? get _sync => widget.account?.sync;
  OnlineSearchController get _onlineSearch =>
      widget.search ?? (_ownedSearch ??= OnlineSearchController());

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refreshIfStale);
    _homeTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      if (_page == _Page.home &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        _refreshIfStale();
      }
    });
    _syncPublisher();
    _loadHistoryCovers();
    if (Platform.isWindows) {
      FocusManager.instance.addEarlyKeyEventHandler(_desktopKeys);
    }
    _searchFocus.addListener(_updateSearchFocus);
    _searchOwner = _sync?.owner;
    _sync?.addListener(_updateCloud);
    _onlineSearch.addListener(_updateSearch);
  }

  @override
  void didUpdateWidget(covariant LibraryShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.account != widget.account) {
      oldWidget.account?.sync.removeListener(_updateCloud);
      _sync?.addListener(_updateCloud);
    }
    _syncPublisher();
    if (oldWidget.search != widget.search) {
      _homeCatalog = null;
      (oldWidget.search ?? _ownedSearch)?.removeListener(_updateSearch);
      _onlineSearch.addListener(_updateSearch);
    }
  }

  late String? _searchOwner = _sync?.owner;
  PlaybackPublisher? _publisher;
  Object? _publisherKey;
  void _syncPublisher() {
    final account = widget.account;
    final sync = _sync;
    final key =
        account != null &&
            sync != null &&
            sync.active &&
            sync.status != SyncStatus.revoked
        ? (account, sync.owner, sync.deviceId, playback)
        : null;
    if (key == _publisherKey) return;
    _publisherKey = key;
    _publisher?.dispose();
    _publisher = key == null
        ? null
        : PlaybackPublisher(playback, key.$1.playerRequest);
  }

  void _updateCloud() {
    _syncPublisher();
    if (_searchOwner != _sync?.owner) {
      _historyCovers.clear();
      _requestedCovers.clear();
      _searchOwner = _sync?.owner;
      _back.clear();
      _forward.clear();
      _panel = null;
      _searchDebounce?.cancel();
      _search.clear();
      _searchScope = SearchScope.all;
      _onlineSearch.clearOnline();
    }
    _loadHistoryCovers();
    setState(() {});
  }

  final _historyCovers = <String, String>{};
  final _requestedCovers = <String>{};
  Future<void> _loadHistoryCovers() async {
    final owner = _sync?.owner;
    if (owner == null) return;
    final ids = _sync!.history
        .map((h) => h.track.key)
        .where((key) => key.startsWith('jiosaavn:'))
        .map((key) => key.split(':').last)
        .where(_requestedCovers.add)
        .toList();
    for (var i = 0; i < ids.length; i += 20) {
      final covers = await _onlineSearch.covers(ids.skip(i).take(20).toList());
      if (!mounted || owner != _sync?.owner) return;
      if (covers.isNotEmpty) setState(() => _historyCovers.addAll(covers));
    }
  }

  void _updateSearch() {
    if (_page == _Page.search) setState(() {});
  }

  void _updateSearchFocus() => setState(() {});

  // Handle transport before focused buttons consume Space as ActivateIntent.
  KeyEventResult _desktopKeys(KeyEvent event) {
    if (!mounted || event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final focus = FocusManager.instance.primaryFocus?.context;
    final editing =
        focus?.findAncestorWidgetOfExactType<EditableText>() != null;
    if (_playerOpen &&
        !editing &&
        event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.keyF &&
        !keys.isControlPressed) {
      Navigator.of(context).maybePop();
      return KeyEventResult.handled;
    }
    if (!editing && _handleWindowsKey(event)) return KeyEventResult.handled;
    if (const SingleActivator(LogicalKeyboardKey.space).accepts(event, keys) &&
        !editing &&
        playback.hasTrack) {
      if (event is KeyDownEvent) unawaited(playback.toggle());
      return KeyEventResult.handled;
    }
    if (const SingleActivator(
      LogicalKeyboardKey.keyK,
      control: true,
    ).accepts(event, keys)) {
      if (event is KeyDownEvent) {
        final shell = ModalRoute.of(context);
        if (shell != null && !shell.isCurrent) {
          if (editing) return KeyEventResult.ignored;
          Navigator.of(context).popUntil((route) => route == shell);
        }
        _focusSearch();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _focusSearch() {
    _navigate(_Page.search);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _page != _Page.search) return;
      _searchFocus.requestFocus();
      _search.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _search.text.length,
      );
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _refreshTracks() {
    _libraryVersion.value++;
    setState(() {
      _tracks = library.tracks();
      _likedIds = {
        for (final track in _tracks)
          if (track.liked) track.id,
      };
    });
  }

  void _ensureHomeSnapshot() {
    final version = _libraryVersion.value;
    final signedIn = _sync?.active == true;
    final pbKey = '${playback.activeId}:${playback.playing}';
    if (_snapshotVersion != version) {
      _snapshotVersion = version;
      _cachedArtists = library.artists(_tracks);
      _cachedAlbums = library.albums(_tracks);
      _cachedPlaylists = library.playlists();
      _cachedGenres = library.genres(_tracks);
      _snapshotSignedIn = signedIn;
      _playbackSnapshotKey = pbKey;
      _cachedRecent = signedIn
          ? const <LocalTrack>[]
          : library.recentlyPlayed();
      _cachedResume = signedIn ? null : library.resumePoint();
      return;
    }
    if (_snapshotSignedIn != signedIn || _playbackSnapshotKey != pbKey) {
      _snapshotSignedIn = signedIn;
      _playbackSnapshotKey = pbKey;
      _cachedRecent = signedIn
          ? const <LocalTrack>[]
          : library.recentlyPlayed();
      _cachedResume = signedIn ? null : library.resumePoint();
    }
  }

  void _navigate(_Page page) {
    if (!_desktop) _shelf = null;
    if (_desktop && (_shelf != null || page != _page)) {
      _visit((page: page, tab: _libraryTab, shelf: null));
      return;
    }
    if (_page == page) {
      if (page == _Page.home) {
        setState(() => _homeFilter = _HomeFilter.all);
        unawaited(_refreshHome());
      }
      return;
    }
    if (page == _Page.home) _refreshIfStale();
    _playRequest++;
    _resolvingKey = null;
    if (_page == _Page.search) _rememberSearch();
    FocusManager.instance.primaryFocus?.unfocus();
    const order = [
      _Page.home,
      _Page.search,
      _Page.library,
      _Page.liked,
      _Page.settings,
    ];
    final from = order.indexOf(_page);
    final to = order.indexOf(page);
    setState(() {
      _tabDirection = to >= from ? 1 : -1;
      _page = page;
    });
  }

  bool _isTrackLiked(LocalTrack track) {
    final sync = _sync;
    if (sync != null && sync.active) return sync.isLiked(track.id);
    return _likedIds.contains(track.id);
  }

  void _toggleTrackLike(LocalTrack track) {
    final sync = _sync;
    final liked = _isTrackLiked(track);
    if (sync != null && sync.active) {
      if (sync.status == SyncStatus.revoked) return;
      sync.setFavorite(TrackMetadata.fromLocal(track), !liked);
    } else {
      library.setLiked(track.id, !liked);
      _libraryVersion.value++;
      setState(() {
        _tracks = library.tracks();
        _likedIds = {
          for (final item in _tracks)
            if (item.liked) item.id,
        };
      });
    }
  }

  // Keep guest favorites on this device. Playback URLs and credentials expire
  // independently, so persist only the metadata needed to find the song.
  late final List<TrackMetadata> _guestFavorites =
      (jsonDecode(library.setting('catalog-likes:guest') ?? '[]') as List)
          .whereType<Map<String, dynamic>>()
          .map(TrackMetadata.fromJson)
          .toList();

  bool _isPlaybackLiked(PlaybackController controller) {
    final current = controller.current;
    if (current != null) return _isTrackLiked(current);
    final remote = controller.remoteCurrent;
    if (remote == null) return false;
    final sync = _sync;
    return sync != null && sync.active
        ? sync.isLiked(remote.key)
        : _guestFavorites.any((track) => track.key == remote.historyKey);
  }

  void _setCatalogLike(TrackMetadata track, bool liked) {
    final sync = _sync;
    if (sync != null && sync.active) {
      if (sync.status != SyncStatus.revoked) sync.setFavorite(track, liked);
      return;
    }
    _guestFavorites.removeWhere((item) => item.key == track.key);
    if (liked) _guestFavorites.insert(0, track);
    library.saveSetting('catalog-likes:guest', jsonEncode(_guestFavorites));
    _libraryVersion.value++;
    setState(() {});
  }

  void _togglePlaybackLike() {
    final current = playback.current;
    if (current != null) {
      _toggleTrackLike(current);
      return;
    }
    final remote = playback.remoteCurrent;
    if (remote == null) return;
    _setCatalogLike(
      TrackMetadata(
        key: _sync?.active == true ? remote.key : remote.historyKey,
        title: remote.title,
        artist: remote.artist,
        album: remote.album,
        durationMs: remote.duration?.inMilliseconds,
      ),
      !_isPlaybackLiked(playback),
    );
  }

  void _openCatalogLike(TrackMetadata track) {
    if (playback.remoteCurrent?.historyKey == track.key ||
        playback.remoteCurrent?.key == track.key) {
      _openPlayer(_reduced);
      return;
    }
    _navigate(_Page.search);
    _searchScope = SearchScope.all;
    _searchFor([track.title, track.artist].join(' ').trim());
  }

  Future<void> _import({bool folder = false}) async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final Iterable<XFile> files;
      if (folder) {
        final path = await getDirectoryPath();
        if (path == null) return;
        files = await Directory(path)
            .list(recursive: true, followLinks: false)
            .where(
              (entry) =>
                  entry is File &&
                  LocalLibrary.extensions.any(
                    (extension) =>
                        entry.path.toLowerCase().endsWith('.$extension'),
                  ),
            )
            .map((entry) => XFile(entry.path))
            .toList();
        if (files.isEmpty && mounted) {
          _notice('No supported audio files in this folder.');
        }
      } else {
        files = await openFiles(
          acceptedTypeGroups: const [
            XTypeGroup(
              label: 'Audio files',
              extensions: LocalLibrary.extensions,
            ),
          ],
        );
      }
      if (files.isEmpty) return;
      final result = await library.importFiles(files);
      if (!mounted) return;
      _refreshTracks();
      final parts = [
        if (result.added > 0) '${result.added} added',
        if (result.duplicates > 0)
          '${result.duplicates} already in your library',
        if (result.failed > 0) '${result.failed} could not be imported',
      ];
      _notice(parts.join(' · '));
      if (result.added > 0 && _page == _Page.home) _navigate(_Page.library);
    } on Exception {
      if (mounted) {
        _notice(
          'Audio files could not be imported. Check the folder and available storage.',
        );
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  void _notice(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  bool get _mobile => MediaQuery.sizeOf(context).width < 780;
  bool get _reduced => _reduceMotion || MediaQuery.disableAnimationsOf(context);

  Future<void> _selectTrack(
    BuildContext source,
    List<LocalTrack> tracks,
    int index, {
    bool lyrics = false,
    String? collectionId,
  }) async {
    if (playback.busy || _playerOpen) return;
    final track = tracks[index];
    final active =
        playback.current?.id == track.id &&
        (collectionId == null || playback.activePlaylistId == collectionId);
    if (!_mobile && !lyrics) {
      if (active) {
        await playback.toggle();
      } else {
        await playback.playTracks(tracks, index, playlistId: collectionId);
      }
      return;
    }
    final route = ModalRoute.of(source);
    final request = ++_playRequest;
    if (_resolvingKey != null) setState(() => _resolvingKey = null);
    FocusManager.instance.primaryFocus?.unfocus();
    if (!active) {
      await playback.playTracks(
        tracks,
        index,
        autoplay: !lyrics,
        playlistId: collectionId,
      );
    } else if (!lyrics && !playback.playing) {
      await playback.toggle();
    }
    if (!mounted ||
        !source.mounted ||
        route?.isCurrent == false ||
        request != _playRequest ||
        playback.current?.id != track.id ||
        playback.error != null) {
      return;
    }
    if (lyrics) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => LyricsView(
            library: library,
            playback: playback,
            preview: widget.preview,
            effects: _effects,
            reduced: _reduced,
            bottomDock: _detailDock(),
          ),
        ),
      );
    } else {
      await _openPlayer(_reduced);
    }
  }

  Future<void> _openPlayer(bool reduced) async {
    if (!playback.hasTrack || _playerOpen) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _playerOpen = true;
    try {
      await _presentPlayer(reduced);
    } finally {
      _playerOpen = false;
      if (mounted && _mobile) _expandedDock.value = true;
    }
  }

  Future<void> _presentPlayer(bool reduced) async {
    final view = ListenableBuilder(
      listenable: Listenable.merge([
        playback,
        ?_sync,
        _libraryVersion,
        _onlineSearch,
      ]),
      builder: (context, _) => Stack(
        fit: StackFit.expand,
        children: [
          AmbientArtworkBackground(
            program: widget.program,
            artworkPath: playback.activeCoverPath,
            artworkUrl: playback.activeCoverUrl,
            effects:
                (Platform.isWindows || _effects) &&
                library.setting('live-background') != 'off',
            reduceMotion: reduced,
            immersive: library.setting('preview-immersive') != 'off',
          ),
          PlayerScreen(
            playback: playback,
            effects: _effects,
            library: library,
            sharedArtwork: _mobile && !reduced,
            bottomDock: _detailDock(returnToPlayer: true, collapse: true),
            lyricsDock: _detailDock(returnToPlayer: true),
            preview: widget.preview,
            downloading:
                playback.remoteCurrent != null &&
                _onlineSearch.isDownloading(playback.remoteCurrent!),
            onDownload: playback.remoteCurrent?.downloadable != true
                ? null
                : () {
                    final item = playback.remoteCurrent;
                    if (item != null) _downloadOnlineItem(item);
                  },
            isLikedTrack: _isPlaybackLiked,
            onToggleLike: _togglePlaybackLike,
            onLibraryChanged: _refreshTracks,
            onNotice: _notice,
          ),
        ],
      ),
    );
    if (!_desktop && MediaQuery.sizeOf(context).width >= 900) {
      await showDialog<void>(
        context: context,
        animationStyle: reduced ? AnimationStyle.noAnimation : null,
        builder: (context) => Dialog(
          clipBehavior: Clip.antiAlias,
          insetPadding: const EdgeInsets.all(28),
          child: SizedBox(width: 960, height: 720, child: view),
        ),
      );
    } else {
      final performance = _glassQuality == GlassQuality.performance;
      final ultra = _glassQuality == GlassQuality.ultra;
      final route = PageRouteBuilder<void>(
        transitionDuration: reduced
            ? Duration.zero
            : Duration(milliseconds: performance ? 130 : (ultra ? 320 : 210)),
        reverseTransitionDuration: reduced
            ? Duration.zero
            : Duration(milliseconds: performance ? 100 : (ultra ? 220 : 160)),
        pageBuilder: (context, animation, secondary) => Scaffold(body: view),
        transitionsBuilder: (context, animation, secondary, child) {
          final fade = FadeTransition(opacity: animation, child: child);
          if (performance) return fade;
          return SlideTransition(
            position:
                Tween(
                  begin: Offset(0, ultra ? .10 : .05),
                  end: Offset.zero,
                ).animate(
                  CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                  ),
                ),
            child: fade,
          );
        },
      );
      await Navigator.of(context).push(route);
      await route.completed;
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduced = _reduced;
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PopScope(
      canPop: _page == _Page.home && _homeFilter == _HomeFilter.all,
      onPopInvokedWithResult: (popped, result) {
        if (popped) return;
        _homeFilter = _HomeFilter.all;
        _navigate(_Page.home);
      },
      child: Scaffold(
        body: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyO, control: true):
                _import,
            const SingleActivator(LogicalKeyboardKey.keyF, control: true):
                _focusSearch,
            if (!Platform.isWindows && _page != _Page.search)
              const SingleActivator(LogicalKeyboardKey.space): playback.toggle,
          },
          child: Focus(
            autofocus: true,
            child: Stack(
              fit: StackFit.expand,
              children: [
                SafeArea(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = constraints.maxWidth >= 780;
                      final gutter = wide ? 28.0 : 16.0;
                      if (wide && Platform.isWindows) {
                        return _windowsShell(constraints.maxWidth);
                      }
                      if (wide) {
                        return Padding(
                          padding: EdgeInsets.fromLTRB(gutter, 23, gutter, 10),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 204,
                                child: _navigation(wide: true),
                              ),
                              const SizedBox(width: 24),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    _header(true),
                                    if (_importing)
                                      const LinearProgressIndicator(
                                        semanticsLabel: 'Importing audio files',
                                      ),
                                    const SizedBox(height: 12),
                                    Expanded(
                                      child: AnimatedSwitcher(
                                        duration: reduced
                                            ? Duration.zero
                                            : Duration(
                                                milliseconds:
                                                    _glassQuality ==
                                                        GlassQuality.performance
                                                    ? 130
                                                    : _glassQuality ==
                                                          GlassQuality.ultra
                                                    ? 320
                                                    : 210,
                                              ),
                                        reverseDuration: reduced
                                            ? Duration.zero
                                            : Duration(
                                                milliseconds:
                                                    _glassQuality ==
                                                        GlassQuality.performance
                                                    ? 100
                                                    : _glassQuality ==
                                                          GlassQuality.ultra
                                                    ? 180
                                                    : 140,
                                              ),
                                        switchInCurve: Curves.easeOutCubic,
                                        switchOutCurve: Curves.easeInCubic,
                                        transitionBuilder: (child, animation) =>
                                            pageTransition(
                                              child,
                                              animation,
                                              quality: _glassQuality,
                                            ),
                                        child: KeyedSubtree(
                                          key: ValueKey(_page),
                                          child: _screen(true),
                                        ),
                                      ),
                                    ),
                                    _wideDock(reduced),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      // Mobile layout: floating bottom dock overlaid above scrolling content
                      // so BackdropFilter genuinely blurs scrolling tracks & album art.
                      return ValueListenableBuilder<bool>(
                        valueListenable: _expandedDock,
                        builder: (context, expanded, _) => Stack(
                          fit: StackFit.expand,
                          children: [
                            Positioned.fill(
                              top: switch (_page) {
                                _Page.home => 0,
                                _Page.search => 10,
                                _ => 64,
                              },
                              bottom:
                                  expanded &&
                                      playback.hasTrack &&
                                      !keyboardVisible
                                  ? 57
                                  : 0,
                              left: gutter,
                              right: gutter,
                              child: RepaintBoundary(
                                child: AnimatedSwitcher(
                                  duration: reduced
                                      ? Duration.zero
                                      : Duration(
                                          milliseconds:
                                              _glassQuality ==
                                                  GlassQuality.performance
                                              ? 130
                                              : _glassQuality ==
                                                    GlassQuality.ultra
                                              ? 280
                                              : 200,
                                        ),
                                  reverseDuration: reduced
                                      ? Duration.zero
                                      : Duration(
                                          milliseconds:
                                              _glassQuality ==
                                                  GlassQuality.performance
                                              ? 100
                                              : _glassQuality ==
                                                    GlassQuality.ultra
                                              ? 200
                                              : 140,
                                        ),
                                  switchInCurve: Curves.easeOutCubic,
                                  switchOutCurve: Curves.easeInCubic,
                                  transitionBuilder: (child, animation) =>
                                      horizontalPageTransition(
                                        child,
                                        animation,
                                        _tabDirection,
                                        quality: _glassQuality,
                                      ),
                                  child: KeyedSubtree(
                                    key: ValueKey(_page),
                                    child: _screen(false),
                                  ),
                                ),
                              ),
                            ),
                            if (_page != _Page.search)
                              Positioned(
                                top: 0,
                                left: 0,
                                right: 0,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Theme.of(context)
                                            .scaffoldBackgroundColor,
                                        Theme.of(context)
                                            .scaffoldBackgroundColor,
                                        Theme.of(context)
                                            .scaffoldBackgroundColor
                                            .withValues(alpha: 0),
                                      ],
                                      stops: const [0, .67, 1],
                                    ),
                                  ),
                                  child: Padding(
                                    padding: EdgeInsets.fromLTRB(
                                      gutter,
                                      8,
                                      gutter,
                                      13,
                                    ),
                                    child: Column(
                                      children: [
                                        _header(false),
                                        if (_importing)
                                          const LinearProgressIndicator(
                                            semanticsLabel:
                                                'Importing audio files',
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            Positioned(
                              left: gutter,
                              right: gutter,
                              bottom: 10,
                              child: _mobileDock(
                                reduced,
                                allowExpansion: !keyboardVisible,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _wideDock(bool reduced) => ListenableBuilder(
    listenable: playback,
    builder: (context, _) => Column(
      children: [
        if (playback.error case final error?)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        PlaybackDock(
          playback: playback,
          effects: _effects,
          compact: false,
          openPlayer: () => _openPlayer(reduced),
        ),
      ],
    ),
  );

  Widget? _detailDock({bool returnToPlayer = false, bool collapse = false}) {
    if (!_mobile) return null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      child: _mobileDock(
        _reduced,
        onArtwork: returnToPlayer ? () => Navigator.of(context).pop() : null,
        collapse: collapse,
        allowExpansion: !returnToPlayer,
      ),
    );
  }

  Widget _mobileDock(
    bool reduced, {
    bool allowExpansion = true,
    VoidCallback? onArtwork,
    bool collapse = false,
  }) => ListenableBuilder(
    listenable: Listenable.merge([playback, _expandedDock]),
    child: _mobileNavigation(reduced),
    builder: (context, navBar) {
      final showTransport =
          allowExpansion &&
          _expandedDock.value &&
          playback.hasTrack &&
          MediaQuery.viewInsetsOf(context).bottom == 0;
      return BackdropGroup(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (playback.error case final error? when onArtwork == null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: LiquidGlassContainer(
                  effects: _effects,
                  radius: 16,
                  blurSigma: 12,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            AnimatedSize(
              duration: reduced ? Duration.zero : MusicTheme.motion,
              curve: Curves.easeOutCubic,
              child: showTransport
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: 7),
                      child: Row(
                        children: [
                          LiquidGlassButton(
                            tooltip: 'Minimize playback controls',
                            size: 52,
                            effects: _effects,
                            onPressed: () => _expandedDock.value = false,
                            icon: const Icon(Icons.keyboard_arrow_down_rounded),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: MiniPlayer(
                              playback: playback,
                              effects: _effects,
                              compact: true,
                              sharedArtwork: !reduced,
                              openPlayer: () => _openPlayer(reduced),
                            ),
                          ),
                        ],
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            Row(
              children: [
                Expanded(child: navBar!),
                if (playback.hasTrack && !showTransport) ...[
                  const SizedBox(width: 10),
                  MiniPlayer.inline(
                    playback: playback,
                    effects: _effects,
                    minimize: collapse,
                    sharedArtwork: onArtwork == null && !reduced,
                    openPlayer: onArtwork ?? () => _openPlayer(reduced),
                  ),
                ],
              ],
            ),
          ],
        ),
      );
    },
  );

  Widget _header(bool wide) => Row(
    children: [
      if (!wide && _page == _Page.home) ...[
        if (widget.preview && _previewSignedIn)
          CircleAvatar(
            radius: 17,
            backgroundImage: previewPortraits['Mira Vale'] == null
                ? null
                : AssetImage(previewPortraits['Mira Vale']!),
          )
        else
          const CircleAvatar(
            radius: 17,
            backgroundColor: MusicTheme.card,
            child: RevolvixMark(size: 25),
          ),
        const SizedBox(width: 10),
      ],
      if (!wide && _page == _Page.home)
        Expanded(
          child: TopFilterChips(
            options: _HomeFilter.values.map((filter) => filter.name).toList(),
            selected: _homeFilter.name,
            onSelected: (value) =>
                setState(() => _homeFilter = _HomeFilter.values.byName(value)),
          ),
        )
      else
        Expanded(
          child: Text(
            _page == _Page.settings ? 'Settings' : _page.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: wide || _page == _Page.settings ? 28 : 22,
              letterSpacing: -.6,
            ),
          ),
        ),
      if (_publisher != null)
        IconButton(
          tooltip: 'Control another device',
          icon: const Icon(Icons.devices_rounded),
          onPressed: () => showGlassSheet(
            context: context,
            builder: (_) => DeviceControls(account: widget.account!),
          ),
        ),
      if (wide)
        FilledButton.tonalIcon(
          onPressed: _importing ? null : _import,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Import audio'),
        )
      else if (_page != _Page.settings) ...[
        if (_page == _Page.home) ...[
          const SizedBox(width: 4),
          LiquidGlassButton(
            size: 40,
            effects: _effects,
            liveBlur: false,
            tooltip: 'Notifications',
            onPressed: () {
              setState(() => _notificationsSeen = true);
              showGlassSheet(
                context: context,
                builder: (_) => const Padding(
                  padding: EdgeInsets.all(24),
                  child: ListTile(
                    title: Text('Notifications'),
                    subtitle: Text('You are all caught up.'),
                  ),
                ),
              );
            },
            icon: Badge(
              isLabelVisible: !_notificationsSeen && widget.preview,
              smallSize: 7,
              backgroundColor: const Color(0xfff55c65),
              child: const Icon(Icons.notifications_none_rounded, size: 20),
            ),
          ),
        ] else ...[
          const SizedBox(width: 6),
          LiquidGlassButton(
            size: 40,
            effects: _effects,
            liveBlur: false,
            tooltip: 'Import audio',
            onPressed: _importing ? null : _import,
            icon: Icon(
              Icons.add_rounded,
              size: 20,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ],
        const SizedBox(width: 8),
        LiquidGlassButton(
          size: 40,
          effects: _effects,
          liveBlur: false,
          tooltip: 'Settings',
          active: _page == _Page.settings,
          onPressed: () => _navigate(_Page.settings),
          icon: Icon(
            Icons.person_outline_rounded,
            size: 20,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ],
    ],
  );

  Widget _mobileNavigation(bool reduced) {
    const destinations = [
      _Page.home,
      _Page.search,
      _Page.library,
      _Page.settings,
    ];
    return NavBar(
      destinations: [
        for (final page in destinations)
          (label: page.label, icon: page.icon, activeIcon: page.selected),
      ],
      selected: _page == _Page.liked ? 2 : destinations.indexOf(_page),
      effects: _effects,
      reduced: reduced,
      onSelected: (index) {
        final base = ModalRoute.of(context);
        if (base != null && !base.isCurrent) {
          Navigator.of(context).popUntil((route) => route == base);
        }
        _navigate(destinations[index]);
      },
    );
  }

  Widget _navigation({required bool wide}) {
    final destinations = _Page.values;
    final buttons = destinations.map((page) {
      final selected = _page == page;
      return Semantics(
        label: wide ? null : page.label,
        selected: selected,
        child: TextButton(
          style: TextButton.styleFrom(
            minimumSize: Size(0, wide ? 48 : 48),
            padding: EdgeInsets.symmetric(
              horizontal: wide ? 12 : 4,
              vertical: wide ? 7 : 10,
            ),
            foregroundColor: selected
                ? Theme.of(context).colorScheme.onSurface
                : Theme.of(context).colorScheme.onSurfaceVariant,
            backgroundColor: selected
                ? Theme.of(context).colorScheme.primary.withValues(alpha: .16)
                : null,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(wide ? 16 : 24),
            ),
          ),
          onPressed: () => _navigate(page),
          child: wide
              ? Row(
                  children: [
                    DestinationMotion(
                      selected: selected,
                      child: Icon(
                        selected ? page.selected : page.icon,
                        color: selected
                            ? Theme.of(context).colorScheme.primary
                            : null,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        page.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                  ],
                )
              : Icon(
                  selected ? page.selected : page.icon,
                  color: selected
                      ? Theme.of(context).colorScheme.onSurface
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                  size: 22,
                ),
        ),
      );
    }).toList();
    return LiquidGlassContainer(
      effects: _effects,
      radius: 30,
      strength: .55,
      blurSigma: 20,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 9, 0, 26),
            child: Row(
              children: [
                RevolvixMark(size: 35),
                SizedBox(width: 8),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'REVOLVIX',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 2.7,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          ...buttons,
          const Spacer(),
          if (Platform.isWindows)
            TextButton.icon(
              onPressed: _importing ? null : () => _import(folder: true),
              icon: const Icon(Icons.create_new_folder_outlined),
              label: const Text('Import folder'),
            ),
        ],
      ),
    );
  }

  Widget _screen(bool wide) => switch (_page) {
    _Page.home => RefreshIndicator(
      onRefresh: _refreshHome,
      child: wide ? _home(true) : _mobileHome(),
    ),

    _Page.search => _searchView(wide),
    _Page.library => LibraryBrowserView(
      onSpotify: widget.preview
          ? null
          : () => showGlassSheet(
              context: context,
              isScrollControlled: true,
              builder: (sheet) => SafeArea(
                child: Padding(
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.viewInsetsOf(sheet).bottom,
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: _imports,
                  ),
                ),
              ),
            ),
      portraits: widget.preview ? previewPortraits : const {},
      library: library,
      playback: playback,
      tracks: _tracks,
      effects: _effects,
      buildTrackRow: _trackRow,
      onOpenCollection: _openShelf,
      onImport: () => _import(),
      onImportFolder: () => _import(folder: true),
      importing: _importing,
      onLibraryChanged: _refreshTracks,
      onNotice: _notice,
    ),
    _Page.liked => _likedView(wide),
    _Page.settings => _settings(wide),
  };

  Future<Map<String, List<SaavnCollection>>>? _homeCatalog;
  DateTime? _loadedAt;
  bool _refreshing = false;
  bool _refreshFailed = false;
  late final AppLifecycleListener _lifecycle;
  late final Timer _homeTimer;
  void _refreshIfStale() {
    if (_loadedAt != null &&
        DateTime.now().difference(_loadedAt!) >= const Duration(minutes: 5)) {
      unawaited(_refreshHome());
    }
  }

  Future<Map<String, List<SaavnCollection>>> _loadHome() {
    _loadedAt = DateTime.now();
    return _onlineSearch.browseHome();
  }

  Future<void> _refreshHome() async {
    if (_refreshing || widget.preview || !mounted) return;
    setState(() => _refreshing = true);
    final previous = _homeCatalog;
    try {
      final data = await _loadHome();
      if (!mounted || previous != _homeCatalog) return;
      if (data.values.any((items) => items.isNotEmpty)) {
        _refreshFailed = false;
        _homeCatalog = Future.value(data);
      } else {
        _refreshFailed = true;
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Widget _catalogShelves(bool wide) => FutureBuilder(
    future: _homeCatalog ??= _loadHome(),
    builder: (context, snapshot) {
      final shelves = snapshot.data;
      if (shelves == null || shelves.values.every((items) => items.isEmpty)) {
        return SliverToBoxAdapter(
          child: snapshot.connectionState == ConnectionState.waiting
              ? const SizedBox.shrink()
              : TextButton.icon(
                  onPressed: _refreshHome,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry JioSaavn'),
                ),
        );
      }
      return SliverMainAxisGroup(
        slivers: [
          if (_refreshFailed)
            const SliverToBoxAdapter(
              child: Text(
                'Showing previous results. JioSaavn could not refresh.',
              ),
            ),
          if (_page == _Page.home)
            SliverToBoxAdapter(
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _refreshing ? null : _refreshHome,
                  icon: const Icon(Icons.refresh),
                  label: Text(_refreshing ? 'Refreshing…' : 'Refresh Home'),
                ),
              ),
            ),
          for (final shelf in shelves.entries)
            if (shelf.value.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: _section(shelf.key, subtitle: 'JioSaavn'),
              ),
              if (wide)
                SliverLayoutBuilder(
                  builder: (context, constraints) {
                    const width = 146.0;
                    final columns =
                        ((constraints.crossAxisExtent + 12) / (width + 12))
                            .floor()
                            .clamp(1, 12);
                    return SliverGrid.builder(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisExtent: width + 68 + _shelfTextGrowth,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                      ),
                      itemCount: shelf.value.length,
                      itemBuilder: (_, i) => Align(
                        alignment: Alignment.topLeft,
                        child: _collectionCard(shelf.value[i], width),
                      ),
                    );
                  },
                )
              else
                SliverToBoxAdapter(
                  child: SnapShelf(
                    key: PageStorageKey(('catalog', shelf.key)),
                    height: 212 + _shelfTextGrowth,
                    itemCount: shelf.value.length,
                    itemBuilder: (_, i) => _collectionCard(shelf.value[i], 150),
                  ),
                ),
            ],
        ],
      );
    },
  );

  Widget _collectionCard(SaavnCollection item, double width) {
    final subtitle = item.subtitle.isEmpty
        ? (item.kind == 'album' ? 'Album' : 'JioSaavn')
        : item.subtitle;
    return SizedBox(
      width: width,
      child: LiquidGlassContainer(
        effects: _effects,
        frosted: false,
        radius: 16,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: () => _openCollection(item),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TrackArtwork(size: width, url: item.artworkUrl, radius: 12),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 7),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _playlistButton(
    String id,
    VoidCallback start, {
    bool enabled = true,
  }) => ListenableBuilder(
    listenable: playback,
    builder: (_, _) {
      final loading = playback.loadingPlaylistId == id;
      final playing = playback.activePlaylistId == id && playback.playing;
      return IconButton(
        tooltip: playing ? 'Pause playlist' : 'Play playlist from beginning',
        onPressed: !enabled || loading || playback.busy
            ? null
            : () {
                if (playing) {
                  unawaited(playback.toggle());
                } else {
                  start();
                }
              },
        icon: loading
            ? const MusicWave(label: 'Loading playlist')
            : DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color:
                      IconTheme.of(context).color ??
                      Theme.of(context).colorScheme.onSurface,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: TransportGlyph(
                    playing: playing,
                    size: 17,
                    color: Theme.of(context).colorScheme.surface,
                  ),
                ),
              ),
      );
    },
  );

  Future<void> _playCollection(
    List<CatalogItem> songs,
    int start,
    String id,
  ) async {
    final request = ++_playRequest;
    final owner = _sync?.owner;
    try {
      final skipped = await playback.playCatalogPlaylist(
        songs,
        start,
        playlistId: id,
        resolve: (song) async {
          if (!mounted || request != _playRequest || owner != _sync?.owner) {
            throw Exception('Playlist request changed');
          }
          return _onlineSearch.resolveItem(
            song,
            id.startsWith('import:') ? const [] : _tracks,
          );
        },
      );
      if (!mounted || request != _playRequest || owner != _sync?.owner) return;
      if (playback.error != null) {
        _notice(playback.error!);
      } else if (skipped > 0) {
        _notice('Skipped $skipped unavailable playlist songs.');
      }
    } on Exception {
      if (mounted && request == _playRequest) {
        _notice('Could not load this playlist. Try again.');
      }
    }
  }

  Future<void> _openCollection(SaavnCollection item) async {
    if (item.song case final song?) {
      await _playOnlineItem(song);
      return;
    }
    final tracks = _onlineSearch.collectionTracks(item);
    final id = 'jiosaavn:${item.kind}:${item.id}';
    await _showSaavnSongs(
      id,
      item.title,
      tracks,
      page: item.page,
      cover: item.artworkUrl,
    );
  }

  Widget get _imports => PlaylistImports(
    key: ValueKey(_sync?.owner),
    owner: _sync?.owner,
    library: library,
    search: _onlineSearch.searchSaavn,
    onOpen: (id, title, songs) => _showSaavnSongs(
      id,
      title,
      Future.value(songs),
      cover: songs.first.artworkUrl,
    ),
  );

  Future<void> _showSaavnSongs(
    String id,
    String title,
    Future<List<CatalogItem>> tracks, {
    Uri? page,
    String? cover,
  }) async {
    await showGlassSheet(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SizedBox(
        height: MediaQuery.sizeOf(sheetContext).height * .73,
        child: FutureBuilder<List<CatalogItem>>(
          future: tracks,
          builder: (_, snapshot) {
            final songs = snapshot.data ?? const <CatalogItem>[];
            return Column(
              children: [
                ListTile(
                  leading: TrackArtwork(size: 46, url: cover, radius: 8),
                  title: Text(title),
                  subtitle: const Text('JioSaavn'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _playlistButton(
                        id,
                        () => _playCollection(songs, 0, id),
                        enabled: songs.isNotEmpty,
                      ),
                      if (page != null)
                        IconButton(
                          tooltip: 'Open on JioSaavn',
                          icon: const Icon(Icons.open_in_new),
                          onPressed: () => launchUrl(
                            page,
                            mode: LaunchMode.externalApplication,
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: snapshot.connectionState != ConnectionState.done
                      ? const Center(
                          child: MusicWave(size: 42, label: 'Loading songs'),
                        )
                      : songs.isEmpty
                      ? const Center(
                          child: Text('The track list is unavailable.'),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                          itemCount: songs.length,
                          itemBuilder: (_, index) {
                            final song = songs[index];
                            return ListTile(
                              leading: TrackArtwork(
                                size: 44,
                                url: song.artworkUrl,
                                radius: 8,
                              ),
                              title: Text(
                                song.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                song.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: const Icon(Icons.play_arrow_rounded),
                              onTap: () => _playCollection(songs, index, id),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  double get _shelfTextGrowth {
    final scaler = MediaQuery.textScalerOf(context);
    return (scaler.scale(15) + scaler.scale(13) - 28).clamp(0.0, 100.0) * 1.4;
  }

  List<({String id, String name, List<CatalogItem> songs, String? cover})>
  _savedImportedPlaylists() {
    final raw = library.setting('saavn-imports.${_sync?.owner ?? 'guest'}');
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return const [];
      final out =
          <
            ({String id, String name, List<CatalogItem> songs, String? cover})
          >[];
      for (final entry in decoded.entries) {
        final data = entry.value;
        if (data is! Map<String, dynamic>) continue;
        final name = (data['name'] as String?)?.trim() ?? '';
        final rows = data['songs'];
        if (name.isEmpty || rows is! List) continue;
        final songs = <CatalogItem>[];
        for (final row in rows) {
          if (row is! Map<String, dynamic>) continue;
          final id = row['id'] as String?;
          final title = row['title'] as String?;
          if (id == null || title == null) continue;
          songs.add(
            CatalogItem(
              source: ProviderSource.jiosaavn,
              externalId: id,
              title: title,
              artist: (row['artist'] as String?) ?? '',
              album: (row['album'] as String?) ?? '',
              artworkUrl: row['cover'] as String?,
              duration: row['ms'] is int
                  ? Duration(milliseconds: row['ms'] as int)
                  : null,
              streamable: true,
              downloadable: row['download'] == true,
            ),
          );
        }
        if (songs.isNotEmpty) {
          out.add((
            id: entry.key,
            name: name,
            songs: songs,
            cover: songs.first.artworkUrl,
          ));
        }
      }
      return out;
    } on Object {
      return const [];
    }
  }

  Widget _jumpBackIn(bool wide) {
    _ensureHomeSnapshot();
    final signedIn = _sync?.active == true;
    final items = <Widget>[];
    const maxItems = 6;

    // An empty or still-loading account history must never fall back to guest plays.
    if (signedIn) {
      for (final point in _sync!.history.take(3)) {
        final track = point.track;
        final local = _tracks.where((t) => t.id == track.key).firstOrNull;
        final url = track.key.startsWith('jiosaavn:')
            ? _historyCovers[track.key.split(':').last]
            : null;
        items.add(
          _jumpTile(
            title: track.title,
            subtitle: 'Recent',
            artwork: TrackArtwork(
              size: 54,
              path: local?.coverPath,
              url: url,
              radius: 0,
            ),
            onTap: () async {
              final resumed = await widget.onResumeHistory?.call(point);
              if (mounted &&
                  resumed == true &&
                  _mobile &&
                  ModalRoute.of(context)?.isCurrent == true) {
                await _openPlayer(_reduced);
              } else if (mounted && resumed != true) {
                _notice(
                  track.key.contains(':')
                      ? 'This recording is unavailable from its provider.'
                      : 'Import the same audio file to resume this track.',
                );
              }
            },
          ),
        );
      }
    } else if (playback.guestRecent.isNotEmpty) {
      for (final item in playback.guestRecent.take(3)) {
        items.add(
          _jumpTile(
            title: item.title,
            subtitle: 'Recent',
            artwork: TrackArtwork(size: 54, url: item.artworkUrl, radius: 0),
            onTap: () => _playOnlineItem(item),
          ),
        );
      }
    } else if (_cachedRecent.isNotEmpty) {
      for (var i = 0; i < _cachedRecent.length && i < 3; i++) {
        final track = _cachedRecent[i];
        items.add(
          _jumpTile(
            title: track.title,
            subtitle: 'Recent',
            artwork: TrackArtwork(size: 54, path: track.coverPath, radius: 0),
            onTap: () => _selectTrack(context, _cachedRecent, i),
          ),
        );
      }
    }

    // 2. Liked Songs shortcut.
    if (items.length < maxItems) {
      items.add(
        _jumpTile(
          title: 'Liked Songs',
          subtitle: 'Playlist',
          artwork: _desktop
              ? _heartArt(64)
              : const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xff4c28a7), Color(0xffa93b8c)],
                    ),
                  ),
                  child: SizedBox.square(
                    dimension: 54,
                    child: Center(
                      child: Icon(
                        Icons.favorite_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  ),
                ),
          onTap: () => _navigate(_Page.liked),
        ),
      );
    }

    // 3. Local playlists.
    for (final playlist in _cachedPlaylists) {
      if (items.length >= maxItems) break;
      items.add(
        _jumpTile(
          title: playlist.name,
          subtitle:
              '${playlist.trackCount} ${playlist.trackCount == 1 ? 'track' : 'tracks'}',
          artwork: TrackArtwork(size: 54, path: playlist.coverPath, radius: 0),
          onTap: () => _openShelf(
            playlist.name,
            library.playlistTracks(playlist.id),
            playlistId: playlist.id,
          ),
        ),
      );
    }

    // 4. Imported / saved online playlists.
    for (final imported in _savedImportedPlaylists()) {
      if (items.length >= maxItems) break;
      items.add(
        _jumpTile(
          title: imported.name,
          subtitle: 'Playlist',
          artwork: TrackArtwork(size: 54, url: imported.cover, radius: 0),
          onTap: () => _showSaavnSongs(
            imported.id,
            imported.name,
            Future.value(imported.songs),
            cover: imported.cover,
          ),
        ),
      );
    }

    // Keep the top grid balanced on a brand-new library.
    if (items.length == 1) {
      items.add(
        _jumpTile(
          title: 'Search music',
          subtitle: 'Discover songs',
          artwork: ColoredBox(
            color: Theme.of(context).colorScheme.primary.withValues(alpha: .20),
            child: SizedBox.square(
              dimension: 54,
              child: Center(
                child: Icon(
                  Icons.explore_rounded,
                  color: Theme.of(context).colorScheme.primary,
                  size: 22,
                ),
              ),
            ),
          ),
          onTap: () => _navigate(_Page.search),
        ),
      );
    }

    final columns = wide && MediaQuery.sizeOf(context).width >= 1280 ? 3 : 2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_desktop)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Jump back in',
              style: TextStyle(
                color: _muted,
                fontWeight: FontWeight.w600,
                fontSize: 12,
                letterSpacing: 1.4,
              ),
            ),
          )
        else
          const SectionHeader(
            'Jump back in',
            subtitle: 'Recent plays & your playlists',
          ),
        LayoutBuilder(
          builder: (context, constraints) {
            const spacing = 10.0;
            final width =
                ((constraints.maxWidth - spacing * (columns - 1)) / columns)
                    .clamp(110.0, 420.0);
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                for (final tile in items) SizedBox(width: width, child: tile),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _jumpTile({
    required String title,
    required String subtitle,
    required Widget artwork,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: _desktop
          ? _card
          : dark
          ? const Color(0xff1c1f26)
          : scheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: dark ? const Color(0x18ffffff) : const Color(0x14000000),
          width: .8,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: _desktop ? 64 : 54,
          child: Row(
            children: [
              SizedBox.square(dimension: _desktop ? 64 : 54, child: artwork),
              const SizedBox(width: 10),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _mobileHome() {
    if (_homeFilter == _HomeFilter.podcasts) {
      return ListView(
        padding: const EdgeInsets.only(top: 65, bottom: 104),
        children: const [
          SectionHeader('Podcasts', subtitle: 'No podcasts in your library.'),
        ],
      );
    }
    if (_homeFilter == _HomeFilter.energize) {
      return Padding(
        padding: const EdgeInsets.only(top: 65),
        child: _trackList(
          [..._tracks.reversed],
          heading: const SectionHeader(
            'Energize',
            subtitle: 'A faster mix from your library',
          ),
          empty: 'Import music to build a listening mix.',
          bottomPadding: 104,
        ),
      );
    }
    if (_homeFilter != _HomeFilter.all) {
      return Padding(
        padding: const EdgeInsets.only(top: 65),
        child: _home(false),
      );
    }
    _ensureHomeSnapshot();
    final tracks = _tracks;
    final recent = _cachedRecent;
    final artists = _cachedArtists;
    final albums = _cachedAlbums;
    final playlists = _cachedPlaylists;
    final hour = DateTime.now().hour;
    final daypart = switch (hour) {
      < 5 => 'late-night',
      < 12 => 'morning',
      < 18 => 'afternoon',
      < 23 => 'evening',
      _ => 'late-night',
    };
    final names = tracks
        .map((track) => track.artist)
        .where((artist) => artist.isNotEmpty)
        .toSet()
        .take(3)
        .join(', ');
    final resume = _cachedResume;
    return CustomScrollView(
      key: const PageStorageKey('mobile-home'),
      physics: const AlwaysScrollableScrollPhysics(),

      slivers: [
        const SliverToBoxAdapter(child: SizedBox(height: 65)),
        SliverToBoxAdapter(child: _jumpBackIn(false)),
        if (!widget.preview) _catalogShelves(false),
        SliverList.list(
          children: [
            if (tracks.isNotEmpty) ...[
              SectionHeader(
                'Quick Picks',
                subtitle:
                    'Fresh $daypart picks${names.isEmpty ? '' : ' · $names'}',
              ),
              LayoutBuilder(
                builder: (context, constraints) => SnapShelf(
                  key: const PageStorageKey('quick-picks'),
                  height: 4 * (60 + _shelfTextGrowth),
                  itemWidth:
                      constraints.maxWidth - (tracks.length > 4 ? 28 : 12),
                  itemCount: (tracks.length / 4).ceil(),
                  itemBuilder: (_, page) => Column(
                    children: [
                      for (
                        var index = page * 4;
                        index < tracks.length && index < page * 4 + 4;
                        index++
                      )
                        _trackRow(tracks, index, compact: true),
                    ],
                  ),
                ),
              ),
            ] else ...[
              const SectionHeader(
                'Quick Picks',
                subtitle: 'Import audio to build your offline rotation',
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.tonalIcon(
                  onPressed: _importing ? null : _import,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Import audio'),
                ),
              ),
            ],
            if (_sync?.active == true && _sync!.history.isNotEmpty) ...[
              const SectionHeader(
                'Listen Again',
                subtitle: 'Rediscover your favorites',
              ),
              for (final point in _sync!.history.take(4)) _historyTile(point),
            ] else if (_sync?.active != true &&
                playback.guestRecent.isNotEmpty) ...[
              const SectionHeader(
                'Listen Again',
                subtitle: 'Recently played on JioSaavn',
              ),
              for (final item in playback.guestRecent.take(4))
                _guestHistoryCard(item),
            ] else if (recent.isNotEmpty) ...[
              const SectionHeader(
                'Listen Again',
                subtitle: 'Rediscover your favorites',
              ),
              _mobileTrackShelf('listen-again', recent),
            ],
            if (artists.isNotEmpty) ...[
              SectionHeader(
                'Your Heavy Rotation',
                subtitle: 'Artists shaping your $daypart listening',
              ),
              SnapShelf(
                key: const PageStorageKey('heavy-rotation'),
                height: 196 + _shelfTextGrowth,
                itemCount: artists.length,
                itemBuilder: (_, index) {
                  final artist = artists[index];
                  return ArtistCircle(
                    portraitAsset: widget.preview
                        ? previewPortraits[artist.name]
                        : null,
                    name: artist.name,
                    coverPath: artist.coverPath,
                    onTap: () => _openShelf(artist.name, artist.tracks),
                  );
                },
              ),
            ],
            if (tracks.length > 1) ...[
              const SectionHeader(
                'Made For You',
                subtitle: 'More new discoveries beyond your library',
              ),
              _mobileTrackShelf(
                'made-for-you',
                tracks.reversed.take(8).toList(),
              ),
              const SectionHeader(
                'Song mixes',
                subtitle: 'Start a mix with a favorite track',
              ),
              if (widget.preview)
                _previewMixes(tracks)
              else
                _genrePlaylists(_cachedGenres),
            ],
            if (widget.preview) ...[
              const SectionHeader(
                'Music videos for you',
                subtitle: 'Featured performances',
              ),
              _previewVideos('featured-videos', tracks),
            ],
            if (albums.isNotEmpty && (tracks.length > 1 || widget.preview)) ...[
              const SectionHeader(
                'Albums for you',
                subtitle: 'Full albums from your library',
              ),
              _albumShelf('albums', albums),
            ],
            if (playlists.isNotEmpty) ...[
              const SectionHeader(
                'Playlists',
                subtitle: 'Collections you’ve put together',
              ),
              SnapShelf(
                key: const PageStorageKey('playlists'),
                height: 198 + _shelfTextGrowth,
                itemCount: playlists.length,
                itemBuilder: (_, index) {
                  final playlist = playlists[index];
                  return CoverCard(
                    width: 150,
                    title: playlist.name,
                    subtitle: '${playlist.trackCount} tracks',
                    artwork: TrackArtwork(size: 150, path: playlist.coverPath),
                    onTap: () => _openShelf(
                      playlist.name,
                      library.playlistTracks(playlist.id),
                      playlistId: playlist.id,
                    ),
                  );
                },
              ),
            ],
            if (widget.preview && tracks.isNotEmpty) ...[
              const SectionHeader(
                'Albums & singles',
                subtitle: 'Recent releases from your artists',
              ),
              _albumShelf('singles', albums.reversed.toList()),
              const SectionHeader(
                'Music videos',
                subtitle: 'More from your rotation',
              ),
              _previewVideos('videos', tracks.reversed.toList()),
            ],
            if (resume != null)
              ListenableBuilder(
                listenable: playback,
                builder: (_, _) => playback.hasTrack
                    ? const SizedBox.shrink()
                    : _localResumeCard(resume),
              ),
          ],
        ),
        SliverToBoxAdapter(child: SizedBox(height: 105)),
      ],
    );
  }

  Widget _mobileTrackShelf(String section, List<LocalTrack> tracks) =>
      SnapShelf(
        key: PageStorageKey(section),
        height: 205 + _shelfTextGrowth,
        itemCount: tracks.length,
        itemBuilder: (_, index) {
          final track = tracks[index];
          return CoverCard(
            width: 150,
            title: track.title,
            subtitle: track.artist,
            artwork: TrackArtwork(size: 150, path: track.coverPath),
            onTap: () => _selectTrack(context, tracks, index),
            actions: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                LikeButton(
                  liked: _isTrackLiked(track),
                  onPressed: () => _toggleTrackLike(track),
                ),
                IconButton(
                  tooltip: 'More options for ${track.title}',
                  onPressed: () =>
                      _openTrackMenu(context, track, tracks, index),
                  icon: const Icon(Icons.more_horiz_rounded),
                ),
              ],
            ),
          );
        },
      );

  Widget _previewMixes(List<LocalTrack> tracks) => SnapShelf(
    key: const PageStorageKey('song-mixes'),
    height: 200 + _shelfTextGrowth,
    itemCount: 3,
    itemBuilder: (_, index) {
      final title = ['New Release Mix', 'After Hours', 'Day Shift'][index];
      final ordered = [...tracks.skip(index), ...tracks.take(index)];
      return CoverCard(
        width: 150,
        title: title,
        subtitle: 'Mix',
        artwork: Stack(
          children: [
            TrackArtwork(size: 150, path: ordered.first.coverPath),
            Positioned(
              left: 8,
              right: 8,
              bottom: 8,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  color: [
                    const Color(0xffc2ec91),
                    const Color(0xffb6a9fd),
                    const Color(0xffffb881),
                  ][index],
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  child: Text(
                    title,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.w800,
                      fontSize: 11,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        onTap: () => _openShelf(title, ordered.take(6).toList()),
      );
    },
  );

  Widget _previewVideos(String section, List<LocalTrack> tracks) => SnapShelf(
    key: PageStorageKey(section),
    height: 169 + _shelfTextGrowth,
    itemWidth: 198,
    itemCount: tracks.length,
    itemBuilder: (_, index) {
      final track = tracks[index];
      return CoverCard(
        width: 198,
        title: track.title,
        subtitle: '2 min 52 sec · Preview',
        artwork: ClipRRect(
          borderRadius: BorderRadius.circular(MusicTheme.cover),
          child: SizedBox(
            width: 198,
            height: 111,
            child: Stack(
              fit: StackFit.expand,
              children: [
                OverflowBox(
                  maxHeight: 198,
                  child: TrackArtwork(size: 198, path: track.coverPath),
                ),
                const Center(
                  child: Icon(
                    Icons.play_circle_outline_rounded,
                    color: Colors.white,
                    size: 33,
                  ),
                ),
              ],
            ),
          ),
        ),
        onTap: () => _openShelf('Video preview · ${track.title}', [track]),
      );
    },
  );

  void _openShelf(
    String name,
    List<LocalTrack> initialTracks, {
    String? playlistId,
  }) {
    if (_desktop) {
      _visit((
        page: _Page.library,
        tab: _libraryTab,
        shelf: (name: name, tracks: initialTracks, id: playlistId),
      ));
      return;
    }
    final collectionId =
        'local:${playlistId ?? '$name:${initialTracks.map((t) => t.id).join()}'}';
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (page) => MusicDetailPage(
          title: name,
          titleAction: ValueListenableBuilder<int>(
            valueListenable: _libraryVersion,
            builder: (_, _, _) {
              final tracks = playlistId == null
                  ? initialTracks
                  : library.playlistTracks(playlistId);
              return _playlistButton(
                collectionId,
                () => playback.playTracks(tracks, 0, playlistId: collectionId),
                enabled: tracks.isNotEmpty,
              );
            },
          ),
          dock: _detailDock(),
          body: ValueListenableBuilder<int>(
            valueListenable: _libraryVersion,
            builder: (context, version, _) {
              final tracks = playlistId == null
                  ? initialTracks
                  : library.playlistTracks(playlistId);
              return CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      children: [
                        if (tracks.isNotEmpty) ...[
                          Center(
                            child: TrackArtwork(
                              size: 176,
                              path: tracks.first.coverPath,
                              radius: 22,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Center(
                            child: FilledButton.icon(
                              icon: const Icon(Icons.play_arrow_rounded),
                              onPressed: () => playback.playTracks(
                                tracks,
                                0,
                                playlistId: collectionId,
                              ),
                              label: Text(
                                'Play ${tracks.length} ${tracks.length == 1 ? 'track' : 'tracks'}',
                              ),
                            ),
                          ),
                          const SizedBox(height: 15),
                        ] else
                          const ListTile(
                            title: Text('No tracks in this collection.'),
                          ),
                      ],
                    ),
                  ),
                  SliverList.builder(
                    itemCount: tracks.length,
                    itemBuilder: (_, index) => _trackRow(
                      tracks,
                      index,
                      playlistId: playlistId,
                      collectionId: collectionId,
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 16)),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _home(bool wide) {
    if (!wide && _homeFilter == _HomeFilter.liked) return _likedView(wide);
    _ensureHomeSnapshot();
    final signedIn = _sync?.active == true;
    final history = signedIn ? _sync!.history : const <CloudResume>[];
    if (!wide && _homeFilter == _HomeFilter.recent) {
      if (signedIn) {
        return history.isEmpty
            ? const Center(child: Text('Tracks you play appear here.'))
            : ListView.builder(
                padding: const EdgeInsets.only(bottom: 104),
                itemCount: history.length,
                itemBuilder: (_, index) => _historyTile(history[index]),
              );
      }
      if (playback.guestRecent.isNotEmpty) {
        return ListView(
          padding: const EdgeInsets.only(bottom: 104),
          children: [
            for (final item in playback.guestRecent) _guestHistoryCard(item),
            if (_cachedRecent.isNotEmpty) _trackRows(_cachedRecent),
          ],
        );
      }
      return _trackList(
        _cachedRecent,
        heading: const SectionHeader(
          'Recently played',
          subtitle: 'Return to a favorite track',
        ),
        empty: 'Tracks you play appear here.',
        bottomPadding: 104,
      );
    }
    if (!wide && _homeFilter == _HomeFilter.playlists) {
      return LibraryBrowserView(
        portraits: widget.preview ? previewPortraits : const {},
        key: const ValueKey('home-playlists'),
        library: library,
        playback: playback,
        tracks: _tracks,
        effects: _effects,
        buildTrackRow: _trackRow,
        onOpenCollection: _openShelf,
        onImport: () => _import(),
        onImportFolder: () => _import(folder: true),
        importing: _importing,
        onLibraryChanged: _refreshTracks,
        onNotice: _notice,
        initialTab: LibraryTab.playlists,
      );
    }

    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning'
        : hour < 18
        ? 'Good afternoon'
        : 'Good evening';
    final recent = _cachedRecent;
    final resume = _cachedResume;
    final genres = _cachedGenres;

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(child: _jumpBackIn(wide)),
        if (!widget.preview) _catalogShelves(wide),
        SliverList.list(
          children: [
            _section('Genre playlists', subtitle: 'Browse by style'),
            _genrePlaylists(genres),
            if (history.isNotEmpty) ...[
              _section(
                'Listening history',
                subtitle: 'Music you played recently',
              ),
              for (final point in history.take(4)) _historyTile(point),
            ],
            LiquidGlassContainer(
              radius: 32,
              effects: _effects,
              frosted: false,
              padding: const EdgeInsets.all(32),
              child: Row(
                children: [
                  Expanded(
                    child: ListenableBuilder(
                      listenable: playback,
                      builder: (_, _) =>
                          _welcome(greeting, resume, playback.hasTrack),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 25, vertical: 10),
                    child: RevolvixMark(size: 145),
                  ),
                ],
              ),
            ),
            if (recent.isNotEmpty) ...[
              _section('Recently played', subtitle: 'Return to a recent track'),
              _trackRows(recent),
            ],
            if (_tracks.isNotEmpty) ...[
              _section('Recently added', subtitle: 'New in your library'),
              _trackRows(_tracks.take(6).toList()),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => _navigate(_Page.library),
                  icon: const Icon(Icons.library_music_outlined, size: 18),
                  label: const Text('View library'),
                ),
              ),
            ],
          ],
        ),
        SliverToBoxAdapter(child: SizedBox(height: wide ? 20 : 104)),
      ],
    );
  }

  Widget _guestHistoryCard(CatalogItem item) => Card(
    clipBehavior: Clip.antiAlias,
    child: SongRow(
      title: item.title,
      artist: item.artist,
      artwork: TrackArtwork(size: 56, url: item.artworkUrl, radius: 10),
      actions: const Icon(Icons.play_circle_fill_rounded, size: 32),
      onTap: () => _playOnlineItem(item),
    ),
  );

  Widget _historyTile(CloudResume point) {
    final track = point.track;
    final local = _tracks.where((t) => t.id == track.key).firstOrNull;
    final url = track.key.startsWith('jiosaavn:')
        ? _historyCovers[track.key.split(':').last]
        : null;
    final ms = track.durationMs ?? 0;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          SongRow(
            artwork: TrackArtwork(
              size: 56,
              path: local?.coverPath,
              url: url,
              radius: 10,
            ),
            title: track.title,
            artist: [
              if (track.artist.isNotEmpty) track.artist,
              formatPosition(point.position),
            ].join(' · '),
            actions: const Icon(Icons.play_circle_fill_rounded, size: 32),
            onTap: () async {
              final resumed = await widget.onResumeHistory?.call(point);
              if (mounted &&
                  resumed == true &&
                  _mobile &&
                  ModalRoute.of(context)?.isCurrent == true) {
                await _openPlayer(_reduced);
              } else if (mounted && resumed != true) {
                _notice(
                  point.track.key.contains(':')
                      ? 'This recording is unavailable from its provider.'
                      : 'Import the same audio file to resume this track.',
                );
              }
            },
          ),
          if (ms > 0)
            LinearProgressIndicator(
              minHeight: 2,
              value: (point.position.inMilliseconds / ms).clamp(0.0, 1.0),
            ),
        ],
      ),
    );
  }

  Widget _localResumeCard(ResumePoint resume) => LiquidGlassContainer(
    effects: _effects,
    frosted: false,
    radius: 22,
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    child: Row(
      children: [
        TrackArtwork(size: 46, path: resume.track.coverPath, radius: 12),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Continue listening',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 12,
                ),
              ),
              Text(
                resume.track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
        FilledButton.tonalIcon(
          onPressed: () => playback.playTracks(
            _tracks,
            _tracks.indexWhere((t) => t.id == resume.track.id),
            position: resume.position,
          ),
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('Resume'),
        ),
      ],
    ),
  );

  Widget _albumShelf(String section, List<LocalAlbum> albums) => SnapShelf(
    key: PageStorageKey(section),
    height: 200 + _shelfTextGrowth,
    itemCount: albums.length,
    itemBuilder: (_, index) {
      final album = albums[index];
      return CoverCard(
        width: 150,
        title: album.name,
        subtitle: album.artist,
        artwork: TrackArtwork(size: 150, path: album.coverPath),
        onTap: () => _openShelf(album.name, album.tracks),
      );
    },
  );

  Future<void> _openTrackMenu(
    BuildContext source,
    LocalTrack track,
    List<LocalTrack> contextTracks,
    int index, {
    String? playlistId,
    String? collectionId,
  }) => showTrackActionsSheet(
    source,
    playlistId: playlistId,
    track: track,
    queueContext: contextTracks,
    indexInContext: index,
    library: library,
    playback: playback,
    isLiked: _isTrackLiked(track),
    onToggleLike: () => _toggleTrackLike(track),
    onOpenLyrics: () => _selectTrack(
      source,
      contextTracks,
      index,
      lyrics: true,
      collectionId: collectionId,
    ),
    onPlay: () =>
        _selectTrack(source, contextTracks, index, collectionId: collectionId),
    onLibraryChanged: _refreshTracks,
    onNotice: _notice,
  );

  Widget _likedView(bool wide) {
    final sync = _sync;
    final bottomPad = wide ? 16.0 : 104.0;
    final localKeys = _tracks.map((track) => track.id).toSet();
    final signedIn = sync != null && sync.active;
    final local = signedIn
        ? _tracks.where((track) => sync.isLiked(track.id)).toList()
        : _tracks.where((track) => track.liked).toList();
    final remote = (signedIn ? sync.favorites : _guestFavorites)
        .where((track) => !localKeys.contains(track.key))
        .toList();
    if (remote.isEmpty) {
      return _trackList(
        local,
        heading: const SectionHeader(
          'Favorites',
          subtitle: 'Songs you’ve liked',
        ),
        empty: 'Tracks you like appear here.',
        bottomPadding: bottomPad,
      );
    }
    return ListView.builder(
      padding: EdgeInsets.only(bottom: bottomPad),
      itemCount: local.length + remote.length + 1,
      itemBuilder: (context, row) {
        if (row == 0) {
          return const SectionHeader(
            'Favorites',
            subtitle: 'Songs you’ve liked',
          );
        }
        final index = row - 1;
        if (index < local.length) return _trackRow(local, index);
        final track = remote[index - local.length];
        return ListTile(
          leading: Icon(
            Icons.cloud_outlined,
            color: Theme.of(context).colorScheme.primary,
          ),
          title: Text(
            track.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: track.key.contains(':')
              ? Text(track.artist, maxLines: 1, overflow: TextOverflow.ellipsis)
              : const Text('Import this audio on this device to play it.'),
          onTap: track.key.contains(':')
              ? () => _openCatalogLike(track)
              : _importing
              ? null
              : _import,
          trailing: LikeButton(
            liked: true,
            onPressed: sync?.status == SyncStatus.revoked
                ? null
                : () => _setCatalogLike(track, false),
          ),
        );
      },
    );
  }

  Widget _welcome(String greeting, ResumePoint? resume, bool active) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        greeting,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 44,
          height: 1.1,
          letterSpacing: -1.2,
        ),
      ),
      const SizedBox(height: 10),
      Text(
        resume != null && !active
            ? resume.track.title
            : _tracks.isEmpty
            ? 'Import your audio files to listen offline.'
            : '${_tracks.length} ${_tracks.length == 1 ? 'track' : 'tracks'} available offline',
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontSize: 15,
        ),
      ),
      const SizedBox(height: 20),
      if (resume != null && !active)
        FilledButton.icon(
          onPressed: () => playback.playTracks(
            _tracks,
            _tracks.indexWhere((track) => track.id == resume.track.id),
            position: resume.position,
          ),
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('Continue listening'),
        )
      else
        FilledButton.icon(
          onPressed: _tracks.isEmpty
              ? (_importing ? null : _import)
              : () => _navigate(_Page.library),
          icon: Icon(
            _tracks.isEmpty ? Icons.add_rounded : Icons.library_music_outlined,
          ),
          label: Text(_tracks.isEmpty ? 'Add your music' : 'Open library'),
        ),
    ],
  );

  Widget _section(String text, {String? subtitle}) =>
      SectionHeader(text, subtitle: subtitle);

  static const _genreMixes = <String, List<(String, String)>>{
    'Hindi pop': [
      ('Aankhein', 'Navjot Ahuja'),
      ('Kasoor', 'Prateek Kuhad'),
      ('Baarishein', 'Anuv Jain'),
    ],
    'Bollywood': [
      ('Dil Diyan Gallan', 'Atif Aslam'),
      ('Iktara', 'Kavita Seth'),
      ('Agar Tum Saath Ho', 'Alka Yagnik, Arijit Singh'),
    ],
    'Pop': [
      ('Blinding Lights', 'The Weeknd'),
      ('Levitating', 'Dua Lipa'),
      ('As It Was', 'Harry Styles'),
    ],
    'Hip-hop': [
      ('Lose Yourself', 'Eminem'),
      ('Alright', 'Kendrick Lamar'),
      ('Big Dawgs', 'Hanumankind'),
    ],
    'Rock': [
      ('Dreams', 'Fleetwood Mac'),
      ('Everlong', 'Foo Fighters'),
      ('Come As You Are', 'Nirvana'),
    ],
    'Electronic': [
      ('Midnight City', 'M83'),
      ('Strobe', 'deadmau5'),
      ('One More Time', 'Daft Punk'),
    ],
  };

  Widget _genrePlaylists(Map<String, List<LocalTrack>> genres) => SizedBox(
    height: 84,
    child: ListView(
      scrollDirection: Axis.horizontal,
      children: [
        for (final entry in _genreMixes.entries)
          _playlistCard(
            entry.key,
            Icons.playlist_play_rounded,
            () => _openGenrePlaylist(entry.key, suggestions: entry.value),
          ),
        for (final entry in genres.entries)
          _playlistCard(
            entry.key,
            Icons.library_music_outlined,
            () => _openGenrePlaylist(entry.key, tracks: entry.value),
          ),
      ],
    ),
  );

  Widget _playlistCard(String title, IconData icon, VoidCallback onTap) =>
      Padding(
        padding: const EdgeInsets.only(right: 8),
        child: SizedBox(
          width: 145,
          child: LiquidGlassContainer(
            effects: _effects,
            frosted: false,
            radius: 20,
            child: TextButton(
              onPressed: onTap,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(height: 4),
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ),
        ),
      );

  Future<void> _openGenrePlaylist(
    String title, {
    List<(String, String)> suggestions = const [],
    List<LocalTrack> tracks = const [],
  }) => showGlassSheet(
    context: context,
    builder: (sheetContext) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: _section(
                title,
                subtitle: tracks.isEmpty
                    ? 'Suggested songs'
                    : 'Songs in this collection',
              ),
            ),
            _playlistButton(
              'genre:$title',
              () => playback.playTracks(tracks, 0, playlistId: 'genre:$title'),
              enabled: tracks.isNotEmpty,
            ),
          ],
        ),
        if (tracks.isNotEmpty)
          Column(
            children: [
              for (var index = 0; index < tracks.length; index++)
                _trackRow(tracks, index, collectionId: 'genre:$title'),
            ],
          ),
        for (final (song, artist) in suggestions)
          ListTile(
            title: Text(song),
            subtitle: Text(artist),
            trailing: const Icon(Icons.search_rounded),
            onTap: () {
              Navigator.pop(sheetContext);
              _navigate(_Page.search);
              _searchScope = SearchScope.all;
              _search.text = '$song $artist';
              _runOnlineSearchNow();
            },
          ),
      ],
    ),
  );

  String get _historyKey => 'search-history:${_sync?.owner ?? 'guest'}';

  List<String> get _recentSearches =>
      (jsonDecode(library.setting(_historyKey) ?? '[]') as List)
          .whereType<String>()
          .toList();

  void _rememberSearch() {
    final query = _search.text.trim();
    if (query.isEmpty) return;
    final history = _recentSearches
      ..removeWhere((old) => old.toLowerCase() == query.toLowerCase())
      ..insert(0, query);
    library.saveSetting(_historyKey, jsonEncode(history.take(20).toList()));
  }

  void _onSearchChanged(String value) {
    setState(() {});
    _searchDebounce?.cancel();
    final query = value.trim();
    _onlineSearch.clearOnline();
    if (query.isEmpty) return;
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      _rememberSearch();
      if (_searchScope != SearchScope.offline &&
          _searchScope != SearchScope.cloud &&
          query.length >= 2) {
        _onlineSearch.searchOnline(query, scope: _searchScope);
      }
    });
  }

  void _runOnlineSearchNow() {
    _rememberSearch();
    _searchDebounce?.cancel();
    final query = _search.text.trim();
    if (query.isEmpty) return;
    _onlineSearch.searchOnline(query, scope: _searchScope);
  }

  void _findOnYouTube(CatalogItem item) {
    _searchDebounce?.cancel();
    _navigate(_Page.search);
    final query = [
      item.title,
      item.artist,
    ].where((part) => part.isNotEmpty).join(' ');
    setState(() {
      _searchScope = SearchScope.youtube;
      _search.text = query;
    });
    _rememberSearch();
    unawaited(
      _onlineSearch.searchOnline(
        query,
        scope: SearchScope.youtube,
        recording: item,
      ),
    );
  }

  void _showYouTubeFallback(CatalogItem item) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('JioSaavn playback unavailable for this song.'),
          action: SnackBarAction(
            label: 'Find on YouTube',
            onPressed: () => _findOnYouTube(item),
          ),
        ),
      );
  }

  Future<void> _playOnlineItem(CatalogItem item) async {
    if (_page == _Page.search) {
      _rememberSearch();
      final term = _search.text.trim();
      if (term.isNotEmpty && item.source == ProviderSource.jiosaavn) {
        final cards = _searchCards;
        cards[term] = {
          'title': item.title,
          'artist': item.artist,
          'cover': item.artworkUrl,
        };
        cards.removeWhere((key, _) => !_recentSearches.contains(key));
        library.saveSetting('cards.$_historyKey', jsonEncode(cards));
      }
    }
    if (_resolvingKey == item.key) return;
    final request = ++_playRequest;
    final owner = _sync?.owner;
    setState(() => _resolvingKey = item.key);
    try {
      if (item.key == playback.activeId && playback.error == null) {
        if (_mobile) {
          await _openPlayer(_reduced);
        } else {
          await playback.toggle();
        }
        return;
      }
      final resolved = await _onlineSearch.resolveItem(item, _tracks);
      if (!mounted || request != _playRequest || owner != _sync?.owner) return;
      if (resolved.localTrack case final local?
          when local.id == playback.current?.id) {
        if (_mobile) {
          await _openPlayer(_reduced);
        } else {
          await playback.toggle();
        }
        return;
      }
      if (resolved.accessDenied && item.source == ProviderSource.youtube) {
        final url = Uri.https('www.youtube.com', '/watch', {
          'v': item.externalId,
        });
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: const Text('YouTube declined in-app playback.'),
              action: SnackBarAction(
                label: 'Open in YouTube',
                onPressed: () async {
                  try {
                    if (await launchUrl(
                      url,
                      mode: LaunchMode.externalApplication,
                    )) {
                      return;
                    }
                  } on Exception {
                    // Fall through to the same message as an unavailable handler.
                  }
                  if (mounted) {
                    _notice('Could not open YouTube on this device.');
                  }
                },
              ),
            ),
          );
        return;
      }
      if (!resolved.isPlayable) {
        if (item.source == ProviderSource.jiosaavn) {
          _showYouTubeFallback(item);
          return;
        }
        _notice(
          resolved.unavailableReason ??
              'Import this track or connect an OpenSubsonic server to play it.',
        );
        return;
      }
      await playback.playCatalogItem(item, resolved);
      if (mounted &&
          request == _playRequest &&
          owner == _sync?.owner &&
          playback.error == null &&
          _mobile &&
          ModalRoute.of(context)?.isCurrent == true) {
        await _openPlayer(_reduced);
      }
      if (mounted &&
          request == _playRequest &&
          owner == _sync?.owner &&
          item.source == ProviderSource.jiosaavn &&
          playback.error != null) {
        _showYouTubeFallback(item);
      }
    } on Exception {
      if (mounted && request == _playRequest) {
        _notice('Could not load this recording. Try again.');
      }
    } finally {
      if (mounted && request == _playRequest) {
        setState(() => _resolvingKey = null);
      }
    }
  }

  Future<void> _downloadOnlineItem(CatalogItem item) async {
    try {
      final result = await _onlineSearch.downloadItem(item, library);
      if (!mounted || result == null) return;
      _refreshTracks();
      if (result.added > 0) {
        _notice('Downloaded ${item.title} to your offline library.');
      } else if (result.duplicates > 0) {
        _notice('${item.title} is already in your offline library.');
      } else {
        _notice('Could not save ${item.title}.');
      }
    } on OpenSubsonicException catch (error) {
      if (mounted) _notice(error.message);
    } on Exception {
      if (mounted) _notice('Could not download ${item.title}.');
    }
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _search.clear();
    _onlineSearch.clearOnline();
    setState(() {});
  }

  void _searchFor(String term) {
    _search.value = TextEditingValue(
      text: term,
      selection: TextSelection.collapsed(offset: term.length),
    );
    _onSearchChanged(term);
  }

  Future<void> _recognizeVoice() async {
    try {
      final words = await const MethodChannel('revolvix/voice')
          .invokeMethod<String>('recognize');
      if (!mounted || _page != _Page.search || words == null || words.isEmpty) {
        return;
      }
      _searchFor(words);
    } on PlatformException {
      if (mounted && _page == _Page.search) {
        _searchFocus.requestFocus();
        _notice('Voice input is unavailable on this device.');
      }
    }
  }

  Widget _searchView(bool wide) {
    final query = _search.text.trim();
    final offlineQuery =
        query.isEmpty ||
            (_searchScope != SearchScope.all &&
                _searchScope != SearchScope.offline)
        ? ''
        : query;
    final cloudMatches =
        query.isEmpty ||
            (_searchScope != SearchScope.all &&
                _searchScope != SearchScope.cloud)
        ? const <CatalogItem>[]
        : _onlineSearch.searchCloud(query, _sync, _tracks);
    final onlineMatches =
        query.isEmpty ||
            _searchScope == SearchScope.offline ||
            _searchScope == SearchScope.cloud
        ? const <CatalogItem>[]
        : _onlineSearch.onlineItems.where((item) {
            if (_searchScope == SearchScope.jiosaavn) {
              return item.source == ProviderSource.jiosaavn;
            }
            if (_searchScope == SearchScope.youtube) {
              return item.source == ProviderSource.youtube;
            }
            if (_searchScope == SearchScope.opensubsonic) {
              return item.source == ProviderSource.opensubsonic;
            }
            if (_searchScope == SearchScope.catalog) {
              return item.source != ProviderSource.opensubsonic;
            }
            return true;
          }).toList();

    final scopes = [
      SearchScope.all,
      SearchScope.offline,
      SearchScope.jiosaavn,
      SearchScope.playlists,
      SearchScope.youtube,
      if (_sync?.active == true) SearchScope.cloud,
      if (_onlineSearch.serverConnected) SearchScope.opensubsonic,
      SearchScope.catalog,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_desktop)
          _desktopTitle('Search')
        else
          Row(
            children: [
              Expanded(
                child: LiquidGlassContainer(
                  effects: _effects,
                  radius: MusicTheme.panel,
                  strength: .6,
                  child: TextField(
                    controller: _search,
                    focusNode: _searchFocus,
                    textInputAction: TextInputAction.search,
                    onChanged: _onSearchChanged,
                    onSubmitted: (_) => _runOnlineSearchNow(),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: _searchFocus.hasFocus
                          ? 'Search Music…'
                          : 'Search Music, Artists, Albums…',
                      hintStyle: MusicTheme.caption(context),
                      border: InputBorder.none,
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: query.isNotEmpty
                          ? IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(Icons.close_rounded),
                              onPressed: _clearSearch,
                            )
                          : Platform.isAndroid
                          ? IconButton.filledTonal(
                              style: IconButton.styleFrom(
                                backgroundColor: Theme.of(context)
                                    .colorScheme
                                    .onSurface
                                    .withValues(alpha: .14),
                                foregroundColor: Theme.of(context)
                                    .colorScheme
                                    .onSurface,
                              ),
                              tooltip: 'Voice input',
                              onPressed: _recognizeVoice,
                              icon: const Icon(
                                Icons.mic_none_rounded,
                                size: 19,
                              ),
                            )
                          : null,
                      contentPadding: const EdgeInsets.symmetric(vertical: 15),
                    ),
                  ),
                ),
              ),
              if (_searchFocus.hasFocus)
                TextButton(
                  onPressed: () {
                    _clearSearch();
                    _searchFocus.unfocus();
                  },
                  child: const Text('Cancel'),
                ),
            ],
          ),
        const SizedBox(height: 10),
        if (_searchFocus.hasFocus || query.isNotEmpty || wide)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (_searchFocus.hasFocus && query.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ActionChip(
                      label: const Text('Your Playlists'),
                      onPressed: () {
                        if (_desktop) {
                          _openLibraryTab(0);
                        } else {
                          _homeFilter = _HomeFilter.playlists;
                          _navigate(_Page.home);
                        }
                      },
                    ),
                  ),
                for (final scope in scopes)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(scope.label),
                      selected: _searchScope == scope,
                      onSelected: (_) {
                        _searchDebounce?.cancel();
                        setState(() => _searchScope = scope);
                        _onlineSearch.clearOnline();
                        if (query.isNotEmpty &&
                            scope != SearchScope.offline &&
                            scope != SearchScope.cloud) {
                          _onlineSearch.searchOnline(query, scope: scope);
                        }
                      },
                    ),
                  ),
              ],
            ),
          ),
        if (_onlineSearch.searching)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(
              semanticsLabel: 'Searching online music catalogs',
            ),
          ),
        const SizedBox(height: 10),
        Expanded(
          child: _LocalMatches(
            query: offlineQuery,
            tracks: _tracks,
            builder: (offline, loading) => _searchResultsList(
              wide: wide,
              query: query,
              offline: offline,
              cloud: cloudMatches,
              online: onlineMatches,
              loadingLocal: loading,
            ),
          ),
        ),
      ],
    );
  }

  Map<String, dynamic> get _searchCards =>
      jsonDecode(library.setting('cards.$_historyKey') ?? '{}')
          as Map<String, dynamic>;

  Widget _recentSearchRow(String term, List<String> history) {
    final card = _searchCards[term] as Map?;
    final match = _tracks
        .where((track) => track.title.toLowerCase() == term.toLowerCase())
        .firstOrNull;
    return SongRow(
      title: term,
      artist: card != null
          ? [
              card['title'],
              card['artist'],
            ].whereType<String>().where((v) => v.isNotEmpty).join(' · ')
          : match == null
          ? ''
          : match.artist.isEmpty
          ? 'Song'
          : 'Song · ${match.artist}',
      artwork: card != null
          ? TrackArtwork(size: 45, url: card['cover'] as String?)
          : match == null
          ? const SizedBox.square(
              dimension: 45,
              child: Icon(Icons.history_rounded),
            )
          : TrackArtwork(size: 45, path: match.coverPath),
      onTap: () => _searchFor(term),
      actions: IconButton(
        tooltip: 'Remove search',
        icon: const Icon(Icons.close_rounded),
        onPressed: () => setState(() {
          history.remove(term);
          library.saveSetting(
            'cards.$_historyKey',
            jsonEncode(_searchCards..remove(term)),
          );
          library.saveSetting(_historyKey, jsonEncode(history));
        }),
      ),
    );
  }

  Widget _searchResultsList({
    required bool wide,
    required String query,
    required List<LocalTrack> offline,
    required List<CatalogItem> cloud,
    required List<CatalogItem> online,
    required bool loadingLocal,
  }) {
    final bottomPad = wide ? 16.0 : 104.0;
    if (query.isEmpty) {
      final history = _recentSearches;
      return CustomScrollView(
        slivers: [
          if (!widget.preview && !_desktop) _catalogShelves(wide),
          if (history.isNotEmpty || _searchFocus.hasFocus) ...[
            SliverToBoxAdapter(
              child: SectionHeader(
                'Recents',
                subtitle: history.isNotEmpty
                    ? 'Recent searches'
                    : 'Searches you make appear here',
              ),
            ),
            SliverList.builder(
              itemCount: history.length,
              itemBuilder: (_, i) => _recentSearchRow(history[i], history),
            ),
          ],
          if (_desktop) ...[
            SliverToBoxAdapter(child: _moods('Browse categories')),
            if (!widget.preview) _catalogShelves(wide),
          ] else if (!_searchFocus.hasFocus) ...[
            const SliverToBoxAdapter(
              child: SectionHeader(
                'Browse Categories',
                subtitle: 'Explore by mood, genre or language',
              ),
            ),
            SliverGrid.builder(
              itemCount: musicCategories.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: wide ? 4 : 2,
                mainAxisExtent: 65 + _shelfTextGrowth,
                mainAxisSpacing: 9,
                crossAxisSpacing: 9,
              ),
              itemBuilder: (_, index) => BrowseCategory(
                category: musicCategories[index],
                coverPath: _tracks.isEmpty
                    ? null
                    : _tracks[index % _tracks.length].coverPath,
                onTap: () {
                  if (widget.preview && _tracks.isNotEmpty) {
                    final tracks = [
                      ..._tracks.skip(index % _tracks.length),
                      ..._tracks.take(index % _tracks.length),
                    ];
                    _openShelf(
                      musicCategories[index].$1,
                      tracks.take(6).toList(),
                    );
                  } else {
                    _searchFor(musicCategories[index].$3);
                  }
                },
              ),
            ),
          ],
          SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
        ],
      );
    }
    final playlists = _onlineSearch.playlists;
    final matchingLists =
        _desktop &&
            (_searchScope == SearchScope.all ||
                _searchScope == SearchScope.playlists ||
                _searchScope == SearchScope.offline)
        ? _cachedPlaylists
              .where((p) => p.name.toLowerCase().contains(query.toLowerCase()))
              .toList()
        : const <LocalPlaylist>[];
    if (playlists.isEmpty &&
        matchingLists.isEmpty &&
        offline.isEmpty &&
        cloud.isEmpty &&
        online.isEmpty &&
        !_onlineSearch.searching &&
        !loadingLocal) {
      return Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, bottomPad),
          child: Text(
            _onlineSearch.onlineError ?? 'No results match your search.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return CustomScrollView(
      slivers: [
        if (loadingLocal)
          const SliverToBoxAdapter(child: LinearProgressIndicator()),
        if (matchingLists.isNotEmpty) ...[
          SliverToBoxAdapter(child: _heading('Your Playlists')),
          SliverList.builder(
            itemCount: matchingLists.length,
            itemBuilder: (_, i) {
              final list = matchingLists[i];
              return ListTile(
                leading: TrackArtwork(size: 42, path: list.coverPath),
                title: _line(list.name, bold: true),
                subtitle: _line('${list.trackCount} songs', small: true),
                onTap: () => _openList(list),
              );
            },
          ),
        ],
        if (offline.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: _section(
              'Offline library',
              subtitle: 'Songs on this device',
            ),
          ),
          if (_desktop)
            _songTable(offline)
          else
            SliverList.builder(
              itemCount: offline.length,
              itemBuilder: (_, i) => _trackRow(offline, i),
            ),
        ],
        if (cloud.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: _section(
              'Synced cloud',
              subtitle: 'Matches from your account',
            ),
          ),
          SliverList.builder(
            itemCount: cloud.length,
            itemBuilder: (_, i) => _catalogRow(cloud[i]),
          ),
        ],
        if (playlists.isNotEmpty) ...[
          SliverList.list(
            children: [
              _section('Playlists', subtitle: 'JioSaavn'),
              if (_searchScope == SearchScope.playlists)
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final item in playlists) _collectionCard(item, 146),
                  ],
                )
              else
                SnapShelf(
                  key: ValueKey(query),
                  height: 212 + _shelfTextGrowth,
                  itemCount: playlists.length,
                  itemBuilder: (_, index) =>
                      _collectionCard(playlists[index], 150),
                ),
            ],
          ),
        ],
        if (online.isNotEmpty) ...[
          SliverList.list(
            children: [
              _section(
                _searchScope == SearchScope.youtube
                    ? 'YouTube results'
                    : _searchScope == SearchScope.jiosaavn
                    ? 'JioSaavn results'
                    : 'Online results',
                subtitle: 'Matches for your search',
              ),
              if (_onlineSearch.correctedQuery case final corrected?)
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                  child: Text(
                    'Showing closest matches for "$corrected"',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.secondary,
                      fontSize: 13,
                    ),
                  ),
                ),
            ],
          ),
          SliverList.builder(
            itemCount: online.length,
            itemBuilder: (_, i) => _catalogRow(online[i]),
          ),
          if (_onlineSearch.attribution case final attribution?)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 6, 12),
                child: Text(
                  attribution,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
        ] else if (_onlineSearch.onlineError case final error?)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
              child: Text(
                error,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
      ],
    );
  }

  bool _repairingArtwork = false;
  Future<void> _repairArtwork() async {
    if (_repairingArtwork) return;
    setState(() => _repairingArtwork = true);
    var repaired = 0;
    try {
      final provider = JioSaavnMetadataProvider();
      for (final track in _tracks) {
        final results = await provider.search('${track.title} ${track.artist}');
        final match = results.items
            .where(
              (item) =>
                  findBestLocalMatch(item, [track]).confidence ==
                      MatchConfidence.exact ||
                  findBestLocalMatch(item, [track]).confidence ==
                      MatchConfidence.high,
            )
            .firstOrNull;
        if (match != null &&
            await library.repairArtwork(track, match.artworkUrl)) {
          repaired++;
        }
        if (!mounted) return;
      }
      _libraryVersion.value++;
      _notice('Updated artwork for $repaired songs.');
    } on Exception {
      if (mounted) {
        _notice('Artwork lookup failed. Check your connection and retry.');
      }
    } finally {
      if (mounted) setState(() => _repairingArtwork = false);
    }
  }

  Future<void> _queueOnline(CatalogItem item) async {
    try {
      final resolved = await _onlineSearch.resolveItem(item, _tracks);
      if (!mounted) return;
      await playback.addToQueueCatalogItem(item, resolved);
      if (mounted) _notice(playback.error ?? 'Added ${item.title} to queue.');
    } on Exception {
      if (mounted) _notice('Could not add this song to the queue. Try again.');
    }
  }

  Widget _queueSwipe(String key, Widget child, Future<void> Function() add) {
    if (!Platform.isAndroid) return child;
    return Dismissible(
      key: ValueKey(key),
      direction: DismissDirection.startToEnd,
      background: const ColoredBox(
        color: Color(0xff176943),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: EdgeInsets.all(20),
            child: Icon(Icons.add_to_queue),
          ),
        ),
      ),
      confirmDismiss: (_) async {
        await add();
        return false;
      },
      child: child,
    );
  }

  Widget _catalogRow(CatalogItem item) {
    final match = findBestLocalMatch(item, _tracks);
    final localMatch =
        match.confidence == MatchConfidence.exact ||
            match.confidence == MatchConfidence.high
        ? match.track
        : null;
    final active =
        localMatch != null && localMatch.id == playback.current?.id ||
        item.key == playback.activeId;
    final officialDestination = switch (item.source) {
      ProviderSource.jiosaavn => 'JioSaavn',
      ProviderSource.itunes => 'Apple Music',
      _ => null,
    };
    final officialLink = localMatch == null && officialDestination != null
        ? item.externalUrl
        : null;
    Future<void> openOfficial() async {
      if (officialLink == null) return;
      _rememberSearch();
      try {
        if (await launchUrl(
          officialLink,
          mode: LaunchMode.externalApplication,
        )) {
          return;
        }
      } on Exception {
        // Show the same message if the platform cannot open the link.
      }
      if (mounted) _notice('Could not open the song on $officialDestination.');
    }

    final downloading = _onlineSearch.isDownloading(item);
    final metaParts = [
      if (localMatch == null) item.attributionLabel ?? item.source.label,
      if (item.detail.isNotEmpty) item.detail,
      if (localMatch != null) 'In library',
      if (item.qualityLabel case final quality? when localMatch == null)
        quality,
      if (item.variant != RecordingVariant.studio) item.variant.label,
      if (item.duration case final dur?) formatPosition(dur),
    ];
    return _queueSwipe(
      item.key,
      Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Material(
          color: active
              ? Theme.of(context).colorScheme.primary.withValues(alpha: .16)
              : const Color(0x44131b2e),
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            selected: active,
            leading: TrackArtwork(
              size: 46,
              path: localMatch?.coverPath,
              url: item.artworkUrl,
              radius: 10,
            ),
            title: Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              metaParts.join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            onTap: officialLink != null && !item.streamable
                ? openOfficial
                : () => _playOnlineItem(item),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (localMatch != null || item.streamable)
                  IconButton(
                    tooltip: 'Add to queue',
                    icon: const Icon(Icons.add_to_queue),
                    onPressed: () => _queueOnline(item),
                  ),
                if (_resolvingKey == item.key)
                  const SizedBox.square(
                    dimension: 20,
                    child: MusicWave(size: 20, label: 'Loading song'),
                  )
                else if (officialLink != null && !item.streamable)
                  IconButton(
                    tooltip: 'Open on $officialDestination',
                    icon: const Icon(Icons.open_in_new),
                    onPressed: openOfficial,
                  )
                else if (localMatch != null || item.streamable)
                  IconButton(
                    tooltip: localMatch != null ? 'Play offline copy' : 'Play',
                    onPressed: () => _playOnlineItem(item),
                    icon: Icon(
                      Icons.play_arrow_rounded,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  )
                else
                  IconButton(
                    tooltip: 'Find full track',
                    icon: const Icon(Icons.search_rounded),
                    onPressed: () => _playOnlineItem(item),
                  ),
                if (officialLink != null &&
                    item.streamable &&
                    !item.downloadable)
                  IconButton(
                    tooltip: 'Open on $officialDestination',
                    icon: const Icon(Icons.open_in_new),
                    onPressed: openOfficial,
                  ),
                if (localMatch == null && item.downloadable)
                  IconButton(
                    tooltip: 'Download offline',
                    onPressed: downloading
                        ? null
                        : () => _downloadOnlineItem(item),
                    icon: downloading
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator.adaptive(
                              strokeWidth: 2,
                            ),
                          )
                        : Icon(
                            Icons.download_rounded,
                            color: Theme.of(context).colorScheme.secondary,
                          ),
                  ),
              ],
            ),
          ),
        ),
      ),
      () => _queueOnline(item),
    );
  }

  Widget _settingsDetail(Widget page) {
    final dock = _detailDock();
    if (dock == null) return page;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: page,
      bottomNavigationBar: SafeArea(top: false, child: dock),
    );
  }

  Future<void> _openAccount() async {
    final account = widget.account;
    if (account == null) return;
    final signedIn = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => _settingsDetail(AccountPage(account: account)),
      ),
    );
    if (mounted && signedIn == true) {
      _homeFilter = _HomeFilter.all;
      _navigate(_Page.home);
    }
  }

  Widget _visualSetting(
    String key,
    IconData icon,
    String title,
    String detail,
  ) {
    final enabled = library.setting(key) != 'off';
    void update(bool value) =>
        setState(() => library.saveSetting(key, value ? 'on' : 'off'));
    return SettingRow(
      icon: icon,
      title: title,
      description: detail,
      onTap: () => update(!enabled),
      control: Toggle(value: enabled, label: title, onChanged: update),
    );
  }

  Widget _liveBackground() => _visualSetting(
    'live-background',
    Icons.gradient_rounded,
    'Live Background',
    'Animate the player with colors sampled from its cover.',
  );

  Future<void> _exportPreview() async {
    final json = const JsonEncoder.withIndent('  ').convert([
      for (final track in _tracks)
        {
          'title': track.title,
          'artist': track.artist,
          'album': track.album,
          'liked': _isTrackLiked(track),
        },
    ]);
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (page) => MusicDetailPage(
          title: 'Export Data',
          dock: _detailDock(),
          body: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(child: SelectableText(json)),
              ),
              FilledButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: json));
                  if (page.mounted) {
                    ScaffoldMessenger.of(page).showSnackBar(
                      const SnackBar(content: Text('JSON copied')),
                    );
                  }
                },
                icon: const Icon(Icons.copy_rounded),
                label: const Text('Copy JSON'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _settings(bool wide) => ListView(
    padding: EdgeInsets.only(bottom: wide ? 20 : 104),
    children: [
      if (_desktop) ...[_desktopTitle('Settings'), _desktopPreferences()],
      ProfileCard(
        email: widget.account?.user?.email,
        preview: widget.preview && _previewSignedIn,
        onSignOut: widget.preview
            ? (_previewSignedIn
                  ? () => setState(() => _previewSignedIn = false)
                  : null)
            : (widget.account?.user == null
                  ? null
                  : () => widget.account?.signOut()),
        onOpen: widget.preview
            ? () => setState(() => _previewSignedIn = true)
            : (widget.account == null ? null : _openAccount),
      ),
      if (widget.preview)
        PreviewAudioSettings(library: library, dock: _detailDock()),
      const SettingsLabel('LYRICS & APPEARANCE'),
      _visualSetting(
        'blur-lyrics',
        Icons.blur_on_rounded,
        'Blur unfocused lyrics',
        'Dim and soften lines away from the active lyric.',
      ),
      if (widget.preview)
        PreviewAudioSettings(
          library: library,
          liveBackground: _liveBackground(),
          dock: _detailDock(),
        )
      else
        _liveBackground(),
      if (widget.preview)
        SettingRow(
          icon: Icons.download_outlined,
          title: 'Export Data',
          description: 'Export the demo library metadata.',
          value: 'JSON',
          onTap: _exportPreview,
        ),
      SettingRow(
        icon: Icons.image_outlined,
        title: 'Repair song artwork',
        description: 'Fetch matching JioSaavn covers for your library.',
        value: _repairingArtwork ? 'Working…' : 'Repair',
        onTap: _repairArtwork,
      ),
      const SettingsLabel('LIBRARY & ACCOUNT'),
      _section('Listening history', subtitle: 'Music you played recently'),
      if (_sync?.active == true)
        if (_sync!.history.isEmpty)
          const ListTile(title: Text('Tracks you play appear here.'))
        else
          for (final point in _sync!.history.take(12)) _historyTile(point)
      else ...[
        for (final item in playback.guestRecent.take(12))
          _guestHistoryCard(item),
        if (library.recentlyPlayed().isNotEmpty)
          _trackRows(library.recentlyPlayed())
        else if (playback.guestRecent.isEmpty)
          const ListTile(title: Text('Tracks you play appear here.')),
      ],
      const SizedBox(height: 12),

      LiquidGlassContainer(
        effects: _effects,
        frosted: false,
        radius: 24,
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            if (widget.account case final account?)
              ListTile(
                leading: Icon(
                  Icons.account_circle_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
                title: Text(
                  account.user == null
                      ? 'Sign in with email'
                      : 'REVOLVIX account',
                ),
                subtitle: Text(
                  account.user?.email ?? 'Sign in to keep your listening history and resume playback',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _openAccount,
              ),
            if (widget.accountConfigurationError)
              const ListTile(
                leading: Icon(Icons.cloud_off_outlined),
                title: Text('Online account setup failed'),
                subtitle: Text(
                  'Check the configured server and secure storage.',
                ),
              ),
            if (!widget.preview)
              ListTile(
                leading: Icon(
                  Icons.dns_outlined,
                  color: Theme.of(context).colorScheme.secondary,
                ),
                title: const Text('Personal media server'),
                subtitle: Text(
                  _onlineSearch.openSubsonic?.config.origin.host ??
                      'Connect an OpenSubsonic or Navidrome server',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        _settingsDetail(MediaServerPage(search: _onlineSearch)),
                  ),
                ),
              ),
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined),
              title: const Text('Import local folder'),
              subtitle: Text(
                '${_tracks.length} ${_tracks.length == 1 ? 'track' : 'tracks'} · ${library.playlists().length} playlists',
              ),
              onTap: _importing ? null : () => _import(folder: true),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      LiquidGlassContainer(
        effects: _effects,
        frosted: false,
        radius: 24,
        padding: const EdgeInsets.all(6),
        child: Column(
          children: [
            ListTile(
              leading: Icon(
                Icons.palette_outlined,
                color: Theme.of(context).colorScheme.primary,
              ),
              title: Text(
                _desktop ? 'Color Theme' : 'Appearance',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            ListTile(
              title: const Text('Dark mode'),
              subtitle: Text(
                Theme.of(context).brightness == Brightness.dark
                    ? 'Black and green'
                    : 'Cream and green',
              ),
              onTap: widget.onDarkModeChanged == null
                  ? null
                  : () => widget.onDarkModeChanged!(
                      Theme.of(context).brightness != Brightness.dark,
                    ),
              trailing: LiquidGlassToggle(
                value: Theme.of(context).brightness == Brightness.dark,
                label: 'Dark mode',
                onChanged: widget.onDarkModeChanged,
              ),
            ),
            ListTile(
              title: const Text('Glass effects'),
              subtitle: const Text('Animated lighting and backdrop blur'),
              onTap: () {
                final next = !_effects;
                library.saveSetting('effects', next ? 'on' : 'off');
                setState(() => _effects = next);
                widget.onGlassChanged?.call(next, _glassQuality);
              },
              trailing: LiquidGlassToggle(
                value: _effects,
                label: 'Glass effects',
                onChanged: (value) {
                  library.saveSetting('effects', value ? 'on' : 'off');
                  setState(() => _effects = value);
                  widget.onGlassChanged?.call(value, _glassQuality);
                },
              ),
            ),
            if (_effects) ...[
              ListTile(
                title: Text(_desktop ? 'Visual Quality Tier' : 'Glass quality'),
                subtitle: Text(_glassQuality.summary),
                trailing: DropdownButton<GlassQuality>(
                  value: _glassQuality,
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final q in GlassQuality.values)
                      DropdownMenuItem(value: q, child: Text(q.label)),
                  ],
                  onChanged: (quality) {
                    if (quality == null) return;
                    library.saveSetting('glass-quality', quality.name);
                    setState(() => _glassQuality = quality);
                    widget.onGlassChanged?.call(_effects, quality);
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Column(
                  children: [
                    for (final q in const [
                      GlassQuality.ultra,
                      GlassQuality.balanced,
                      GlassQuality.performance,
                    ])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Material(
                          color: _glassQuality == q
                              ? Theme.of(context).colorScheme.primary
                                    .withValues(alpha: .14)
                              : Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(
                              color: _glassQuality == q
                                  ? Theme.of(context).colorScheme.primary
                                        .withValues(alpha: .5)
                                  : Theme.of(context).colorScheme.outlineVariant
                                        .withValues(alpha: .35),
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () {
                              library.saveSetting('glass-quality', q.name);
                              setState(() => _glassQuality = q);
                              widget.onGlassChanged?.call(_effects, q);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    switch (q) {
                                      GlassQuality.ultra =>
                                        Icons.auto_awesome_rounded,
                                      GlassQuality.balanced =>
                                        Icons.blur_on_rounded,
                                      GlassQuality.performance =>
                                        Icons.speed_rounded,
                                    },
                                    size: 18,
                                    color: _glassQuality == q
                                        ? Theme.of(context).colorScheme.primary
                                        : Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          q.label,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13,
                                          ),
                                        ),
                                        Text(
                                          q.summary,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (_glassQuality == q)
                                    Icon(
                                      Icons.check_circle_rounded,
                                      size: 18,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            ListTile(
              title: const Text('Reduce motion'),
              onTap: () {
                final next = !_reduceMotion;
                library.saveSetting('reduce-motion', next ? 'on' : 'off');
                setState(() => _reduceMotion = next);
                widget.onReduceMotionChanged?.call(next);
              },
              trailing: LiquidGlassToggle(
                value: _reduceMotion,
                label: 'Reduce motion',
                onChanged: (value) {
                  library.saveSetting('reduce-motion', value ? 'on' : 'off');
                  setState(() => _reduceMotion = value);
                  widget.onReduceMotionChanged?.call(value);
                },
              ),
            ),
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('About REVOLVIX'),
              onTap: () => showAboutDialog(
                context: context,
                applicationName: 'REVOLVIX',
                applicationVersion: '0.1.0',
                applicationIcon: const RevolvixMark(size: 44),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _trackList(
    List<LocalTrack> tracks, {
    required String empty,
    double bottomPadding = 16,
    SectionHeader? heading,
  }) {
    if (tracks.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, bottomPadding),
          child: Text(
            empty,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return CustomScrollView(
      slivers: [
        if (heading != null) SliverToBoxAdapter(child: heading),
        SliverPadding(
          padding: EdgeInsets.only(bottom: bottomPadding),
          sliver: SliverList.builder(
            itemCount: tracks.length,
            itemBuilder: (context, index) => _trackRow(tracks, index),
          ),
        ),
      ],
    );
  }

  Widget _trackRows(List<LocalTrack> tracks, {bool compact = false}) => Column(
    children: List.generate(
      tracks.length,
      (index) => _trackRow(tracks, index, compact: compact),
    ),
  );

  Widget _trackRow(
    List<LocalTrack> tracks,
    int index, {
    bool compact = false,
    String? playlistId,
    String? collectionId,
  }) {
    final track = tracks[index];
    return ListenableBuilder(
      listenable: Listenable.merge([playback, ?_sync, _libraryVersion]),
      builder: (context, _) {
        final active =
            track.id == playback.current?.id &&
            (playback.playing || playback.player.position > Duration.zero);
        final liked = _isTrackLiked(track);
        return _queueSwipe(
          track.id,
          SongRow(
            title: track.title,
            artist: track.artist.isEmpty ? track.detail : track.artist,
            compact: compact,
            active: active,
            artwork: TrackArtwork(size: 50, path: track.coverPath),
            onTap: () => _selectTrack(
              context,
              tracks,
              index,
              collectionId: collectionId,
            ),
            actions: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                LikeButton(
                  liked: liked,
                  onPressed: _sync?.status == SyncStatus.revoked
                      ? null
                      : () => _toggleTrackLike(track),
                ),
                IconButton(
                  tooltip: 'More options for ${track.title}',
                  onPressed: () => _openTrackMenu(
                    context,
                    track,
                    tracks,
                    index,
                    playlistId: playlistId,
                    collectionId: collectionId,
                  ),
                  icon: const Icon(Icons.more_vert_rounded, size: 20),
                ),
              ],
            ),
          ),
          () async {
            await playback.addToQueue(track);
            if (mounted) {
              _notice(playback.error ?? 'Added ${track.title} to queue.');
            }
          },
        );
      },
    );
  }

  @override
  void dispose() {
    if (Platform.isWindows) {
      FocusManager.instance.removeEarlyKeyEventHandler(_desktopKeys);
    }
    _searchDebounce?.cancel();
    _sync?.removeListener(_updateCloud);
    (widget.search ?? _ownedSearch)?.removeListener(_updateSearch);
    _ownedSearch?.dispose();
    _publisher?.dispose();
    _homeTimer.cancel();
    _lifecycle.dispose();
    _expandedDock.dispose();
    _libraryVersion.dispose();
    _searchFocus.dispose();
    _search.dispose();
    super.dispose();
  }
}

/// Keep the ranking work local to the results pane. Provider responses and
/// keyboard layout changes can rebuild the shell many times per keystroke.
class _LocalMatches extends StatefulWidget {
  const _LocalMatches({
    required this.query,
    required this.tracks,
    required this.builder,
  });
  final String query;
  final List<LocalTrack> tracks;
  final Widget Function(List<LocalTrack>, bool) builder;
  @override
  State<_LocalMatches> createState() => _LocalMatchesState();
}

class _LocalMatchesState extends State<_LocalMatches> {
  Timer? _timer;
  int _generation = 0;
  List<LocalTrack>? _results;
  @override
  void initState() {
    super.initState();
    _rank();
  }

  @override
  void didUpdateWidget(_LocalMatches old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query || old.tracks != widget.tracks) _rank();
  }

  void _rank() {
    _timer?.cancel();
    final generation = ++_generation;
    final query = widget.query;
    final tracks = widget.tracks;
    if (query.isEmpty) {
      _results = const [];
    } else if (tracks.length <= 80) {
      _results = LocalLibrary.searchTracks(tracks, query);
    } else {
      _results = null;
      _timer = Timer(const Duration(milliseconds: 100), () async {
        final matches = await _rankAsync(tracks, query);
        if (mounted && generation == _generation) {
          setState(() => _results = matches);
        }
      });
    }
  }

  static Future<List<LocalTrack>> _rankAsync(
    List<LocalTrack> tracks,
    String query,
  ) => Isolate.run(() => LocalLibrary.searchTracks(tracks, query));
  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(_results ?? const [], _results == null);
}
