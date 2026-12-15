import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:material_ui/material_ui.dart';

import '../design_system/liquid_glass.dart';
import '../features/library/library_views.dart';
import '../features/library/local_library.dart';
import '../features/library/playlist_sheets.dart';
import '../features/library/top_filter_chips.dart';
import '../features/lyrics/lyrics_sheet.dart';
import '../features/online/account_page.dart';
import '../features/online/cloud_account.dart';
import '../features/online/library_sync.dart';
import '../features/online/sync_models.dart';
import '../features/playback/playback_controller.dart';
import '../features/playback/player_view.dart';
import '../features/providers/media_server_page.dart';
import '../features/providers/online_search_controller.dart';
import '../features/providers/opensubsonic_provider.dart';
import '../features/providers/provider_contracts.dart';
import '../features/providers/recording_matcher.dart';

enum _HomeFilter { all, liked, recent, playlists }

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
    this.onResumeHistory,
    this.accountConfigurationError = false,
    this.search,
  });

  final LocalLibrary library;
  final PlaybackController playback;
  final ui.FragmentProgram? program;
  final CloudAccount? account;
  final Future<bool> Function(CloudResume)? onResumeHistory;
  final ValueChanged<bool>? onDarkModeChanged;
  final bool accountConfigurationError;
  final OnlineSearchController? search;

  @override
  State<LibraryShell> createState() => _LibraryShellState();
}

class _LibraryShellState extends State<LibraryShell> {
  final _search = TextEditingController();
  final _libraryVersion = ValueNotifier<int>(0);
  _Page _page = _Page.home;
  SearchScope _searchScope = SearchScope.all;
  Timer? _searchDebounce;
  OnlineSearchController? _ownedSearch;
  late bool _effects = widget.library.setting('effects') != 'off';
  late bool _reduceMotion = widget.library.setting('reduce-motion') == 'on';
  late List<LocalTrack> _tracks = widget.library.tracks();
  bool _importing = false;
  bool _showDockNavigation = false;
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
    _searchOwner = _sync?.owner;
    _sync?.addListener(_updateCloud);
    _onlineSearch.addListener(_updateCloud);
  }

  @override
  void didUpdateWidget(covariant LibraryShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.account != widget.account) {
      oldWidget.account?.sync.removeListener(_updateCloud);
      _sync?.addListener(_updateCloud);
    }
    if (oldWidget.search != widget.search) {
      (oldWidget.search ?? _ownedSearch)?.removeListener(_updateCloud);
      _onlineSearch.addListener(_updateCloud);
    }
  }

  late String? _searchOwner = _sync?.owner;
  void _updateCloud() {
    if (_searchOwner != _sync?.owner) {
      _searchOwner = _sync?.owner;
      _searchDebounce?.cancel();
      _search.clear();
      _searchScope = SearchScope.all;
      _onlineSearch.clearOnline();
    }
    setState(() {});
  }

  void _refreshTracks() {
    _libraryVersion.value++;
    setState(() => _tracks = library.tracks());
  }

  void _navigate(_Page page) {
    if (_page == page) return;
    if (_page == _Page.search) _rememberSearch();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _page = page);
  }

  bool _isTrackLiked(LocalTrack track) {
    final sync = _sync;
    if (sync != null && sync.active) return sync.isLiked(track.id);
    return _tracks.any((item) => item.id == track.id && item.liked);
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
      setState(() => _tracks = library.tracks());
    }
  }

  bool _isPlaybackLiked(PlaybackController controller) {
    final current = controller.current;
    if (current != null) return _isTrackLiked(current);
    final remote = controller.remoteCurrent;
    final sync = _sync;
    if (remote != null && sync != null && sync.active) {
      return sync.isLiked(remote.key);
    }
    return false;
  }

  void _togglePlaybackLike() {
    final current = playback.current;
    if (current != null) {
      _toggleTrackLike(current);
      return;
    }
    final remote = playback.remoteCurrent;
    final sync = _sync;
    if (remote != null && sync != null && sync.active) {
      if (sync.status == SyncStatus.revoked) return;
      final meta = TrackMetadata(
        key: remote.key,
        title: remote.title,
        artist: remote.artist,
        album: remote.album,
        durationMs: remote.duration?.inMilliseconds,
      );
      sync.setFavorite(meta, !sync.isLiked(remote.key));
      return;
    }
    _notice('Import or download this track to save likes locally.');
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
      setState(() => _tracks = library.tracks());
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

  Future<void> _openPlayer(bool reduced) async {
    if (!playback.hasTrack) return;
    final view = ListenableBuilder(
      listenable: Listenable.merge([playback, ?_sync, _libraryVersion]),
      builder: (context, _) => Stack(
        fit: StackFit.expand,
        children: [
          AmbientArtworkBackground(
            program: widget.program,
            artworkPath: playback.activeCoverPath,
            artworkUrl: playback.activeCoverUrl,
            effects: _effects,
            reduceMotion: reduced,
            immersive: true,
          ),
          PlayerView(
            playback: playback,
            effects: _effects,
            library: library,
            isLikedTrack: _isPlaybackLiked,
            onToggleLike: _togglePlaybackLike,
            onLibraryChanged: _refreshTracks,
            onNotice: _notice,
          ),
        ],
      ),
    );
    if (MediaQuery.sizeOf(context).width >= 900) {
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
      await Navigator.of(context).push<void>(
        PageRouteBuilder(
          transitionDuration: reduced
              ? Duration.zero
              : const Duration(milliseconds: 260),
          reverseTransitionDuration: reduced
              ? Duration.zero
              : const Duration(milliseconds: 200),
          pageBuilder: (context, animation, secondary) => Scaffold(body: view),
          transitionsBuilder: (context, animation, secondary, child) =>
              SlideTransition(
                position: Tween(begin: const Offset(0, .12), end: Offset.zero)
                    .animate(
                      CurvedAnimation(
                        parent: animation,
                        curve: Curves.easeOutCubic,
                      ),
                    ),
                child: FadeTransition(opacity: animation, child: child),
              ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduced = _reduceMotion || MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      body: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyO, control: true):
              _import,
          const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
              _navigate(_Page.search),
          if (_page != _Page.search)
            const SingleActivator(LogicalKeyboardKey.space): playback.toggle,
        },
        child: Focus(
          autofocus: true,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ListenableBuilder(
                listenable: playback,
                builder: (context, _) => AmbientArtworkBackground(
                  program: widget.program,
                  artworkPath: playback.activeCoverPath,
                  artworkUrl: playback.activeCoverUrl,
                  effects: _effects,
                  reduceMotion: reduced,
                ),
              ),
              SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 780;
                    final gutter = wide ? 28.0 : 16.0;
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
                                crossAxisAlignment: CrossAxisAlignment.stretch,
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
                                          : const Duration(milliseconds: 200),
                                      switchInCurve: Curves.easeOutCubic,
                                      switchOutCurve: Curves.easeInCubic,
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
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        Padding(
                          padding: EdgeInsets.fromLTRB(gutter, 10, gutter, 0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _header(false),
                              if (_importing)
                                const LinearProgressIndicator(
                                  semanticsLabel: 'Importing audio files',
                                ),
                              const SizedBox(height: 10),
                              Expanded(
                                child: AnimatedSwitcher(
                                  duration: reduced
                                      ? Duration.zero
                                      : const Duration(milliseconds: 200),
                                  switchInCurve: Curves.easeOutCubic,
                                  switchOutCurve: Curves.easeInCubic,
                                  child: KeyedSubtree(
                                    key: ValueKey(_page),
                                    child: _screen(false),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Positioned(
                          left: gutter,
                          right: gutter,
                          bottom: 10,
                          child: _mobileDock(reduced),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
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

  Widget _mobileDock(bool reduced) => ListenableBuilder(
    listenable: playback,
    builder: (context, _) {
      final dock = PlaybackDock(
        playback: playback,
        effects: _effects,
        compact: true,
        openPlayer: () => _openPlayer(reduced),
      );
      final showNav = !playback.hasTrack || _showDockNavigation;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (playback.error case final error?)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: LiquidGlassContainer(
                effects: _effects,
                radius: 16,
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
          AnimatedSwitcher(
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: showNav
                ? Row(
                    key: const ValueKey('dock-nav'),
                    children: [
                      Expanded(child: _navigation(wide: false)),
                      if (playback.hasTrack) ...[
                        const SizedBox(width: 10),
                        LiquidGlassButton(
                          size: 54,
                          effects: _effects,
                          tooltip: 'Show playback controls',
                          onPressed: () =>
                              setState(() => _showDockNavigation = false),
                          icon: TrackArtwork(
                            size: 46,
                            radius: 23,
                            path: playback.activeCoverPath,
                            url: playback.activeCoverUrl,
                          ),
                        ),
                      ],
                    ],
                  )
                : Row(
                    key: const ValueKey('dock-player'),
                    children: [
                      LiquidGlassButton(
                        size: 54,
                        effects: _effects,
                        tooltip: 'Show navigation',
                        onPressed: () =>
                            setState(() => _showDockNavigation = true),
                        icon: Icon(
                          _page.selected,
                          color: Theme.of(context).colorScheme.onSurface,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: dock),
                    ],
                  ),
          ),
        ],
      );
    },
  );

  Widget _header(bool wide) => Row(
    children: [
      if (!wide) ...[const RevolvixMark(size: 30), const SizedBox(width: 10)],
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
            _page.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: wide ? 27 : 22,
              letterSpacing: -.6,
            ),
          ),
        ),
      if (wide)
        FilledButton.tonalIcon(
          onPressed: _importing ? null : _import,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Import audio'),
        )
      else ...[
        const SizedBox(width: 6),
        LiquidGlassButton(
          size: 40,
          effects: _effects,
          tooltip: 'Import audio',
          onPressed: _importing ? null : _import,
          icon: Icon(
            Icons.add_rounded,
            size: 20,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        const SizedBox(width: 8),
        LiquidGlassButton(
          size: 40,
          effects: _effects,
          tooltip: 'Settings',
          active: _page == _Page.settings,
          onPressed: () => _navigate(_Page.settings),
          icon: Icon(
            Icons.tune_rounded,
            size: 19,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ],
    ],
  );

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
                    Icon(
                      selected ? page.selected : page.icon,
                      color: selected
                          ? Theme.of(context).colorScheme.primary
                          : null,
                      size: 20,
                    ),
                    const SizedBox(width: 12),
                    Text(page.label, style: const TextStyle(fontSize: 14)),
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
    if (!wide) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (final button in buttons)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: LiquidGlassContainer(
                  effects: _effects,
                  radius: 26,
                  blurSigma: 20,
                  child: button,
                ),
              ),
            ),
        ],
      );
    }
    return LiquidGlassContainer(
      effects: _effects,
      radius: 30,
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
    _Page.home => _home(wide),
    _Page.search => _searchView(wide),
    _Page.library => LibraryBrowserView(
      library: library,
      playback: playback,
      tracks: _tracks,
      effects: _effects,
      buildTrackRow: _trackRow,
      onImport: () => _import(),
      onImportFolder: () => _import(folder: true),
      importing: _importing,
      onLibraryChanged: _refreshTracks,
      onNotice: _notice,
    ),
    _Page.liked => _likedView(wide),
    _Page.settings => _settings(wide),
  };

  Widget _home(bool wide) => ListenableBuilder(
    listenable: playback,
    builder: (context, _) {
      if (!wide && _homeFilter == _HomeFilter.liked) return _likedView(wide);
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
        return _trackList(
          library.recentlyPlayed(),
          empty: 'Tracks you play appear here.',
          bottomPadding: 104,
        );
      }
      if (!wide && _homeFilter == _HomeFilter.playlists) {
        return LibraryBrowserView(
          key: const ValueKey('home-playlists'),
          library: library,
          playback: playback,
          tracks: _tracks,
          effects: _effects,
          buildTrackRow: _trackRow,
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
      final recent = signedIn ? const <LocalTrack>[] : library.recentlyPlayed();
      final albums = library.albums();
      final resume = signedIn ? null : library.resumePoint();
      final active = playback.hasTrack;
      final quickArtists = _tracks
          .take(4)
          .map((t) => t.artist.trim())
          .where((a) => a.isNotEmpty)
          .toSet()
          .join(', ');
      final genres = library.genres();

      return ListView(
        padding: EdgeInsets.only(bottom: wide ? 20 : 104),
        children: [
          _section('Genre playlists'),
          _genrePlaylists(genres),
          if (history.isNotEmpty) ...[
            _section('Listening history'),
            for (final point in history.take(4)) _historyTile(point),
          ],
          if (wide || _tracks.isEmpty)
            LiquidGlassContainer(
              radius: 32,
              effects: _effects,
              padding: EdgeInsets.all(wide ? 32 : 21),
              child: Flex(
                direction: wide ? Axis.horizontal : Axis.vertical,
                crossAxisAlignment: wide
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: [
                  if (!wide) ...[
                    const RevolvixMark(size: 58),
                    const SizedBox(height: 12),
                  ],
                  if (wide)
                    Expanded(child: _welcome(greeting, resume, active, wide))
                  else
                    _welcome(greeting, resume, active, wide),
                  if (wide)
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 25,
                        vertical: 10,
                      ),
                      child: RevolvixMark(size: 145),
                    ),
                ],
              ),
            ),
          if (!wide && _tracks.isNotEmpty) ...[
            _section(
              'Quick picks',
              subtitle: quickArtists.isEmpty
                  ? 'Fresh picks from your offline library'
                  : 'Fresh picks · $quickArtists',
            ),
            _trackRows(_tracks.take(4).toList(), compact: true),
            if (recent.isNotEmpty) ...[
              _section(
                'Listen again',
                subtitle: 'Rediscover your recent plays',
              ),
              _recentShelf(recent),
            ],
            if (albums.isNotEmpty) ...[
              _section('Your albums', subtitle: 'Grouped from your library'),
              _albumShelf(albums),
            ],
            if (_tracks.length > 4) ...[
              _section('Recently added'),
              _recentShelf(_tracks.skip(4).take(8).toList()),
            ],
            if (resume != null && !active) ...[
              const SizedBox(height: 16),
              _localResumeCard(resume),
            ],
          ],
          if (wide && recent.isNotEmpty) ...[
            _section('Recently played'),
            _trackRows(recent),
          ],
          if (_tracks.isNotEmpty) ...[
            if (wide) ...[
              _section('Recently added'),
              _trackRows(_tracks.take(6).toList()),
            ],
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
      );
    },
  );

  Widget _historyTile(CloudResume point) => ListTile(
    leading: const Icon(Icons.history),
    title: Text(point.track.title),
    subtitle: Text(
      [
        if (point.track.artist.isNotEmpty) point.track.artist,
        formatPosition(point.position),
      ].join(' · '),
    ),
    trailing: const Icon(Icons.play_arrow_rounded),
    onTap: () async {
      final resumed = await widget.onResumeHistory?.call(point);
      if (mounted && resumed != true) {
        _notice(
          point.track.key.contains(':')
              ? 'This recording is unavailable from its provider.'
              : 'Import the same audio file to resume this track.',
        );
      }
    },
  );

  Widget _localResumeCard(ResumePoint resume) => LiquidGlassContainer(
    effects: _effects,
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

  Widget _recentShelf(List<LocalTrack> tracks) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (var i = 0; i < tracks.length; i++) _shelfCard(tracks, i)],
    ),
  );

  Widget _shelfCard(List<LocalTrack> tracks, int index) {
    final track = tracks[index];
    final liked = _isTrackLiked(track);
    return Padding(
      padding: const EdgeInsets.only(right: 14),
      child: SizedBox(
        width: 158,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => playback.playTracks(tracks, index),
              child: TrackArtwork(size: 158, radius: 14, path: track.coverPath),
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                      if (track.artist.isNotEmpty)
                        Text(
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                ),
                InkResponse(
                  radius: 18,
                  onTap: () => _toggleTrackLike(track),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      liked
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      size: 17,
                      color: liked
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                InkResponse(
                  radius: 18,
                  onTap: () => _openTrackMenu(track, tracks, index),
                  child: Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(
                      Icons.more_vert_rounded,
                      size: 17,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _albumShelf(List<LocalAlbum> albums) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final album in albums)
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: SizedBox(
              width: 152,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => playback.playTracks(album.tracks, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TrackArtwork(size: 152, radius: 14, path: album.coverPath),
                    const SizedBox(height: 8),
                    Text(
                      album.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    Text(
                      '${album.artist} · ${album.tracks.length} ${album.tracks.length == 1 ? 'track' : 'tracks'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Future<void> _openTrackMenu(
    LocalTrack track,
    List<LocalTrack> contextTracks,
    int index,
  ) => showTrackActionsSheet(
    context,
    track: track,
    queueContext: contextTracks,
    indexInContext: index,
    library: library,
    playback: playback,
    isLiked: _isTrackLiked(track),
    onToggleLike: () => _toggleTrackLike(track),
    onOpenLyrics: () => showGlassSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,

      builder: (_) => SizedBox(
        height: MediaQuery.sizeOf(context).height * .76,
        child: LyricsPanel(library: library, playback: playback),
      ),
    ),
    onLibraryChanged: _refreshTracks,
    onNotice: _notice,
  );

  Widget _likedView(bool wide) {
    final sync = _sync;
    final bottomPad = wide ? 16.0 : 104.0;
    if (sync == null || !sync.active) {
      return _trackList(
        _tracks.where((track) => track.liked).toList(),
        empty: 'Tracks you like appear here.',
        bottomPadding: bottomPad,
      );
    }
    final localKeys = _tracks.map((track) => track.id).toSet();
    final local = _tracks.where((track) => sync.isLiked(track.id)).toList();
    final remote = sync.favorites
        .where((track) => !localKeys.contains(track.key))
        .toList();
    if (remote.isEmpty) {
      return _trackList(
        local,
        empty: 'Tracks you like appear here.',
        bottomPadding: bottomPad,
      );
    }
    return ListView.builder(
      padding: EdgeInsets.only(bottom: bottomPad),
      itemCount: local.length + remote.length,
      itemBuilder: (context, index) {
        if (index < local.length) return _trackRow(local, index);
        final track = remote[index - local.length];
        return ListTile(
          leading: Icon(
            Icons.cloud_outlined,
            color: Theme.of(context).colorScheme.primary,
          ),
          title: Text(track.title),
          subtitle: const Text('Import this audio on this device to play it.'),
          onTap: _importing ? null : _import,
          trailing: IconButton(
            tooltip: 'Remove from liked songs',
            onPressed: sync.status == SyncStatus.revoked
                ? null
                : () => sync.setFavorite(track, false),
            icon: Icon(
              Icons.favorite_rounded,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        );
      },
    );
  }

  Widget _welcome(
    String greeting,
    ResumePoint? resume,
    bool active,
    bool wide,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        greeting,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: wide ? 44 : 29,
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

  Widget _section(String text, {String? subtitle}) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 20, 2, 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          text,
          style: const TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.w800,
            letterSpacing: -.4,
          ),
        ),
        if (subtitle != null && subtitle.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 13,
            ),
          ),
        ],
      ],
    ),
  );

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
        _section(title),
        if (tracks.isNotEmpty) _trackRows(tracks),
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
    if (query.isEmpty) {
      _onlineSearch.clearOnline();
      return;
    }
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
    _onlineSearch.searchOnline(
      query,
      scope:
          _searchScope == SearchScope.offline ||
              _searchScope == SearchScope.cloud
          ? SearchScope.all
          : _searchScope,
    );
  }

  Future<void> _playOnlineItem(CatalogItem item) async {
    if (_page == _Page.search) _rememberSearch();
    if (_resolvingKey == item.key) return;
    final request = ++_playRequest;
    final owner = _sync?.owner;
    setState(() => _resolvingKey = item.key);
    try {
      if (item.key == playback.activeId) {
        await playback.toggle();
        return;
      }
      final resolved = await _onlineSearch.resolveItem(item, _tracks);
      if (!mounted || request != _playRequest || owner != _sync?.owner) return;
      if (resolved.localTrack case final local?
          when local.id == playback.current?.id) {
        await playback.toggle();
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
        _notice(
          resolved.unavailableReason ??
              'Import this track or connect an OpenSubsonic server to play it.',
        );
        return;
      }
      await playback.playCatalogItem(item, resolved);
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
      setState(() => _tracks = library.tracks());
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

  Widget _searchView(bool wide) {
    final query = _search.text.trim();
    final offlineMatches =
        query.isEmpty ||
            (_searchScope != SearchScope.all &&
                _searchScope != SearchScope.offline)
        ? const <LocalTrack>[]
        : library.tracks(query: query);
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
      if (_sync?.active == true) SearchScope.cloud,
      if (_onlineSearch.serverConnected) SearchScope.opensubsonic,
      SearchScope.catalog,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _search,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: _onSearchChanged,
          onSubmitted: (_) => _runOnlineSearchNow(),
          decoration: InputDecoration(
            labelText: 'Find tracks, artists or albums',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: query.isEmpty
                ? null
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Search online',
                        icon: const Icon(Icons.travel_explore_rounded),
                        onPressed: _runOnlineSearchNow,
                      ),
                      IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _searchDebounce?.cancel();
                          _search.clear();
                          _onlineSearch.clearOnline();
                          setState(() {});
                        },
                      ),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final scope in scopes)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(scope.label),
                    selected: _searchScope == scope,
                    onSelected: (_) {
                      _searchDebounce?.cancel();
                      setState(() => _searchScope = scope);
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
          child: _searchResultsList(
            wide: wide,
            query: query,
            offline: offlineMatches,
            cloud: cloudMatches,
            online: onlineMatches,
          ),
        ),
      ],
    );
  }

  Widget _searchResultsList({
    required bool wide,
    required String query,
    required List<LocalTrack> offline,
    required List<CatalogItem> cloud,
    required List<CatalogItem> online,
  }) {
    final bottomPad = wide ? 16.0 : 104.0;
    if (query.isEmpty) {
      final history = _recentSearches;
      if (history.isNotEmpty) {
        return ListView(
          padding: EdgeInsets.only(bottom: bottomPad),
          children: [
            ListTile(
              title: const Text('Recent searches'),
              trailing: TextButton(
                onPressed: () =>
                    setState(() => library.saveSetting(_historyKey, '[]')),
                child: const Text('Clear all'),
              ),
            ),
            for (final term in history)
              ListTile(
                leading: const Icon(Icons.history),
                title: Text(term),
                onTap: () {
                  _search.text = term;
                  _onSearchChanged(term);
                },
                trailing: IconButton(
                  tooltip: 'Remove search',
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() {
                    history.remove(term);
                    library.saveSetting(_historyKey, jsonEncode(history));
                  }),
                ),
              ),
          ],
        );
      }
      return Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, bottomPad),
          child: Text(
            'Search your offline library, synced cloud likes, or online catalogs.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    if (offline.isEmpty &&
        cloud.isEmpty &&
        online.isEmpty &&
        !_onlineSearch.searching) {
      return Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, bottomPad),
          child: Text(
            _onlineSearch.onlineError ?? 'No tracks match your search.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return ListView(
      padding: EdgeInsets.only(bottom: bottomPad),
      children: [
        if (offline.isNotEmpty) ...[
          _section('Offline library'),
          _trackRows(offline),
        ],
        if (cloud.isNotEmpty) ...[
          _section('Synced cloud'),
          for (final item in cloud) _catalogRow(item),
        ],
        if (online.isNotEmpty) ...[
          _section('Online results'),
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
          for (final item in online) _catalogRow(item),
          if (_onlineSearch.attribution case final attribution?)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 12),
              child: Text(
                attribution,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 12,
                ),
              ),
            ),
        ] else if (_onlineSearch.onlineError case final error?)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
            child: Text(
              error,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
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
      if (item.detail.isNotEmpty) item.detail,
      if (localMatch != null)
        'In library'
      else
        item.attributionLabel ?? item.source.label,
      if (item.qualityLabel case final quality? when localMatch == null)
        quality,
      if (item.variant != RecordingVariant.studio) item.variant.label,
      if (item.duration case final dur?) formatPosition(dur),
    ];
    return Padding(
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
          title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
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
              if (_resolvingKey == item.key)
                const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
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
              if (officialLink != null && item.streamable)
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
    );
  }

  Widget _settings(bool wide) => ListView(
    padding: EdgeInsets.only(bottom: wide ? 20 : 104),
    children: [
      _section('Listening history'),
      if (_sync?.active == true)
        if (_sync!.history.isEmpty)
          const ListTile(title: Text('Tracks you play appear here.'))
        else
          for (final point in _sync!.history.take(12)) _historyTile(point)
      else if (library.recentlyPlayed().isEmpty)
        const ListTile(title: Text('Tracks you play appear here.'))
      else
        _trackRows(library.recentlyPlayed()),
      const SizedBox(height: 12),

      LiquidGlassContainer(
        effects: _effects,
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
                onTap: () async {
                  final signedIn = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AccountPage(account: account),
                    ),
                  );
                  if (mounted && signedIn == true) {
                    _homeFilter = _HomeFilter.all;
                    _navigate(_Page.home);
                  }
                },
              ),
            if (widget.accountConfigurationError)
              const ListTile(
                leading: Icon(Icons.cloud_off_outlined),
                title: Text('Online account setup failed'),
                subtitle: Text(
                  'Check the configured server and secure storage.',
                ),
              ),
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
                  builder: (_) => MediaServerPage(search: _onlineSearch),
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
                'Appearance',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            SwitchListTile(
              title: const Text('Dark mode'),
              subtitle: Text(
                Theme.of(context).brightness == Brightness.dark
                    ? 'Black and green'
                    : 'Cream and green',
              ),
              value: Theme.of(context).brightness == Brightness.dark,
              onChanged: widget.onDarkModeChanged,
            ),
            SwitchListTile(
              title: const Text('Glass effects'),
              subtitle: const Text('Animated lighting and backdrop blur'),
              value: _effects,
              onChanged: (value) {
                library.saveSetting('effects', value ? 'on' : 'off');
                setState(() => _effects = value);
              },
            ),
            SwitchListTile(
              title: const Text('Reduce motion'),
              value: _reduceMotion,
              onChanged: (value) {
                library.saveSetting('reduce-motion', value ? 'on' : 'off');
                setState(() => _reduceMotion = value);
              },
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
    return ListView.builder(
      padding: EdgeInsets.only(bottom: bottomPadding),
      itemCount: tracks.length,
      itemBuilder: (context, index) => _trackRow(tracks, index),
    );
  }

  Widget _trackRows(List<LocalTrack> tracks, {bool compact = false}) => Column(
    children: List.generate(
      tracks.length,
      (index) => _trackRow(tracks, index, compact: compact),
    ),
  );

  Widget _trackRow(List<LocalTrack> tracks, int index, {bool compact = false}) {
    final track = tracks[index];
    return ListenableBuilder(
      listenable: playback,
      builder: (context, _) {
        final active = track.id == playback.current?.id;
        final liked = _isTrackLiked(track);
        return Padding(
          padding: EdgeInsets.only(bottom: compact ? 2 : 4),
          child: Material(
            color: active
                ? Theme.of(context).colorScheme.primary.withValues(alpha: .16)
                : compact
                ? Colors.transparent
                : const Color(0x26131b2e),
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              selected: active,
              dense: compact,
              contentPadding: EdgeInsets.symmetric(
                horizontal: compact ? 4 : 10,
                vertical: compact ? 1 : 2,
              ),
              leading: TrackArtwork(
                size: compact ? 48 : 46,
                path: track.coverPath,
                radius: 10,
              ),
              title: Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: compact ? 15 : 15,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              subtitle: track.detail.isEmpty
                  ? null
                  : Text(
                      track.detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
              onTap: () => active
                  ? playback.toggle()
                  : playback.playTracks(tracks, index),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: liked ? 'Remove from liked songs' : 'Like song',
                    onPressed: _sync?.status == SyncStatus.revoked
                        ? null
                        : () => _toggleTrackLike(track),
                    icon: Icon(
                      liked
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      size: 20,
                      color: liked
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  IconButton(
                    tooltip: 'More options for ${track.title}',
                    onPressed: () => _openTrackMenu(track, tracks, index),
                    icon: Icon(
                      Icons.more_vert_rounded,
                      size: 20,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _sync?.removeListener(_updateCloud);
    (widget.search ?? _ownedSearch)?.removeListener(_updateCloud);
    _ownedSearch?.dispose();
    _libraryVersion.dispose();
    _search.dispose();
    super.dispose();
  }
}
