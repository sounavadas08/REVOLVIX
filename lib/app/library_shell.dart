import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../design_system/liquid_glass.dart';
import '../features/library/local_library.dart';
import '../features/library/top_filter_chips.dart';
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
    this.accountConfigurationError = false,
    this.search,
  });

  final LocalLibrary library;
  final PlaybackController playback;
  final ui.FragmentProgram? program;
  final CloudAccount? account;
  final bool accountConfigurationError;
  final OnlineSearchController? search;

  @override
  State<LibraryShell> createState() => _LibraryShellState();
}

class _LibraryShellState extends State<LibraryShell> {
  final _search = TextEditingController();
  _Page _page = _Page.home;
  SearchScope _searchScope = SearchScope.all;
  Timer? _searchDebounce;
  OnlineSearchController? _ownedSearch;
  late bool _effects = widget.library.setting('effects') != 'off';
  late bool _reduceMotion = widget.library.setting('reduce-motion') == 'on';
  late List<LocalTrack> _tracks = widget.library.tracks();
  bool _importing = false;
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

  void _updateCloud() => setState(() {});

  void _navigate(_Page page) {
    if (_page == page) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _page = page);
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
      listenable: playback,
      builder: (context, _) => Stack(
        fit: StackFit.expand,
        children: [
          AmbientArtworkBackground(
            program: widget.program,
            artworkPath: playback.activeCoverPath,
            effects: _effects,
            reduceMotion: reduced,
          ),
          PlayerView(playback: playback, effects: _effects),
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
                  effects: _effects,
                  reduceMotion: reduced,
                ),
              ),
              SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 780;
                    final gutter = wide ? 28.0 : 16.0;
                    return Padding(
                      padding: EdgeInsets.fromLTRB(
                        gutter,
                        wide ? 23 : 10,
                        gutter,
                        10,
                      ),
                      child: Row(
                        children: [
                          if (wide) ...[
                            SizedBox(
                              width: 204,
                              child: _navigation(wide: true),
                            ),
                            const SizedBox(width: 24),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _header(wide),
                                if (_importing)
                                  const LinearProgressIndicator(
                                    semanticsLabel: 'Importing audio files',
                                  ),
                                const SizedBox(height: 12),
                                Expanded(
                                  child: AnimatedSwitcher(
                                    duration: reduced
                                        ? Duration.zero
                                        : const Duration(milliseconds: 190),
                                    child: KeyedSubtree(
                                      key: ValueKey(_page),
                                      child: _screen(wide),
                                    ),
                                  ),
                                ),
                                ListenableBuilder(
                                  listenable: playback,
                                  builder: (context, _) {
                                    if (playback.error case final error?) {
                                      return Padding(
                                        padding: const EdgeInsets.all(8),
                                        child: Text(
                                          error,
                                          style: TextStyle(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .error,
                                          ),
                                        ),
                                      );
                                    }
                                    if (wide) {
                                      return PlaybackDock(
                                        playback: playback,
                                        effects: _effects,
                                        openPlayer: () => _openPlayer(reduced),
                                      );
                                    }
                                    return Row(
                                      children: [
                                        Expanded(child: _navigation(wide: false)),
                                        if (playback.hasTrack) ...[
                                          const SizedBox(width: 10),
                                          GestureDetector(
                                            onTap: () => _openPlayer(reduced),
                                            child: Container(
                                              width: 56,
                                              height: 56,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                boxShadow: const [
                                                  BoxShadow(
                                                    color: Color(0x66000000),
                                                    blurRadius: 12,
                                                    offset: Offset(0, 4),
                                                  ),
                                                ],
                                              ),
                                              child: LiquidGlassContainer(
                                                radius: 28,
                                                effects: _effects,
                                                padding: const EdgeInsets.all(3),
                                                child: TrackArtwork(
                                                  size: 50,
                                                  radius: 25,
                                                  path: playback.activeCoverPath,
                                                  url: playback.activeCoverUrl,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    );
                                  },
                                ),
                              ],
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
    );
  }

  Widget _header(bool wide) => Row(
    children: [
      if (!wide) ...[const RevolvixMark(size: 29), const SizedBox(width: 8)],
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
      else
        IconButton(
          tooltip: 'Import audio',
          onPressed: _importing ? null : _import,
          icon: const Icon(Icons.add_rounded),
        ),
      if (!wide)
        IconButton(
          tooltip: 'Settings',
          onPressed: () => _navigate(_Page.settings),
          icon: const Icon(Icons.tune_rounded),
        ),
    ],
  );

  Widget _navigation({required bool wide}) {
    final destinations = wide
        ? _Page.values
        : [
            _Page.home,
            _Page.search,
            _Page.library,
            _Page.liked,
            _Page.settings,
          ];
    final buttons = destinations.map((page) {
      final selected = _page == page;
      return Semantics(
        selected: selected,
        child: TextButton(
          style: TextButton.styleFrom(
            minimumSize: Size(0, wide ? 48 : 52),
            padding: EdgeInsets.symmetric(
              horizontal: wide ? 12 : 8,
              vertical: wide ? 7 : 12,
            ),
            foregroundColor: selected ? textColor : mutedColor,
            backgroundColor: selected
                ? (wide ? const Color(0x28b8a8ff) : const Color(0x33ffffff))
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
                      color: selected ? accentColor : null,
                      size: 20,
                    ),
                    const SizedBox(width: 12),
                    Text(
                      page.label,
                      style: const TextStyle(fontSize: 14),
                    ),
                  ],
                )
              : Icon(
                  selected ? page.selected : page.icon,
                  color: selected ? textColor : mutedColor,
                  size: 22,
                ),
        ),
      );
    }).toList();
    return LiquidGlassContainer(
      effects: _effects,
      radius: 28,
      padding: EdgeInsets.all(wide ? 12 : 5),
      child: wide
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(4, 9, 0, 26),
                  child: Row(
                    children: [
                      RevolvixMark(size: 35),
                      SizedBox(width: 8),
                      Text(
                        'REVOLVIX',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          letterSpacing: 2.7,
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
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: buttons
                  .map((button) => Expanded(child: button))
                  .toList(),
            ),
    );
  }

  Widget _screen(bool wide) => switch (_page) {
    _Page.home => _home(wide),
    _Page.search => _searchView(),
    _Page.library => _trackList(
      _tracks,
      empty: 'Import audio to start your library.',
    ),
    _Page.liked => _likedView(),
    _Page.settings => _settings(),
  };

  Widget _home(bool wide) => ListenableBuilder(
    listenable: playback,
    builder: (context, _) {
      final hour = DateTime.now().hour;
      final greeting = hour < 12
          ? 'Good morning'
          : hour < 18
          ? 'Good afternoon'
          : 'Good evening';
      final recent = library.recentlyPlayed();
      final resume = library.resumePoint();
      final active = playback.hasTrack;
      return ListView(
        padding: const EdgeInsets.only(bottom: 14),
        children: [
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
                    padding: EdgeInsets.symmetric(horizontal: 25, vertical: 10),
                    child: RevolvixMark(size: 145),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          TopFilterChips(
            options: const ['Feel good', 'Party', 'Relax', 'Focus', 'Workout'],
            onSelected: (option) => _notice('Selected $option'),
          ),
          if (_sync?.resumeOffer case final point? when !active)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: _cloudResume(point),
            ),
          if (recent.isNotEmpty) ...[
            _section('Recently played'),
            _trackRows(recent),
          ],
          if (_tracks.isNotEmpty) ...[
            _section('Recently added'),
            _trackRows(_tracks.take(6).toList()),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => _navigate(_Page.library),
                child: const Text('View library'),
              ),
            ),
          ],
        ],
      );
    },
  );

  Widget _cloudResume(CloudResume point) {
    final index = _tracks.indexWhere((track) => track.id == point.track.key);
    return LiquidGlassContainer(
      effects: _effects,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: const Icon(Icons.devices_outlined, color: accentColor),
            title: const Text('Resume from another device'),
            subtitle: Text(
              '${point.track.title} · ${formatPosition(point.position)}',
            ),
            trailing: IconButton(
              onPressed: () => _sync?.dismissResume(point.revision),
              icon: const Icon(Icons.close),
              tooltip: 'Dismiss resume suggestion',
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: index >= 0
                  ? FilledButton.tonal(
                      onPressed: () => playback.playTracks(
                        _tracks,
                        index,
                        position: point.position,
                      ),
                      child: const Text('Resume on this device'),
                    )
                  : TextButton(
                      onPressed: _importing ? null : _import,
                      child: const Text('Import the same audio file to resume'),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _likedView() {
    final sync = _sync;
    if (sync == null || !sync.active) {
      return _trackList(
        _tracks.where((track) => track.liked).toList(),
        empty: 'Tracks you like appear here.',
      );
    }
    final localKeys = _tracks.map((track) => track.id).toSet();
    final local = _tracks.where((track) => sync.isLiked(track.id)).toList();
    final remote = sync.favorites
        .where((track) => !localKeys.contains(track.key))
        .toList();
    if (remote.isEmpty) {
      return _trackList(local, empty: 'Tracks you like appear here.');
    }
    return ListView.builder(
      itemCount: local.length + remote.length,
      itemBuilder: (context, index) {
        if (index < local.length) return _trackRow(local, index);
        final track = remote[index - local.length];
        return ListTile(
          leading: const Icon(Icons.cloud_outlined, color: accentColor),
          title: Text(track.title),
          subtitle: const Text('Import this audio on this device to play it.'),
          onTap: _importing ? null : _import,
          trailing: IconButton(
            tooltip: 'Remove from liked songs',
            onPressed: sync.status == SyncStatus.revoked
                ? null
                : () => sync.setFavorite(track, false),
            icon: const Icon(Icons.favorite_rounded, color: accentColor),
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
        style: const TextStyle(color: mutedColor, fontSize: 15),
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

  Widget _section(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(5, 24, 5, 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
    ),
  );

  void _onSearchChanged(String value) {
    setState(() {});
    _searchDebounce?.cancel();
    final query = value.trim();
    if (query.isEmpty) {
      _onlineSearch.clearOnline();
      return;
    }
    if (_searchScope == SearchScope.offline ||
        _searchScope == SearchScope.cloud ||
        query.length < 2) {
      return;
    }
    _searchDebounce = Timer(
      const Duration(milliseconds: 500),
      () => _onlineSearch.searchOnline(query, scope: _searchScope),
    );
  }

  void _runOnlineSearchNow() {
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
    if (_resolvingKey == item.key) return;
    final request = ++_playRequest;
    setState(() => _resolvingKey = item.key);
    try {
      if (item.key == playback.activeId) {
        await playback.toggle();
        return;
      }
      final resolved = await _onlineSearch.resolveItem(item, _tracks);
      if (!mounted || request != _playRequest) return;
      if (resolved.localTrack case final local?
          when local.id == playback.current?.id) {
        await playback.toggle();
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
      if (mounted && request == _playRequest) setState(() => _resolvingKey = null);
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

  Widget _searchView() {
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
    required String query,
    required List<LocalTrack> offline,
    required List<CatalogItem> cloud,
    required List<CatalogItem> online,
  }) {
    if (query.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Text(
            'Search your offline library, synced cloud likes, or online catalogs.',
            textAlign: TextAlign.center,
            style: TextStyle(color: mutedColor),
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
          padding: const EdgeInsets.all(20),
          child: Text(
            _onlineSearch.onlineError ?? 'No tracks match your search.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: mutedColor),
          ),
        ),
      );
    }
    return ListView(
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
                style: const TextStyle(color: cyanColor, fontSize: 13),
              ),
            ),
          for (final item in online) _catalogRow(item),
          if (_onlineSearch.attribution case final attribution?)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 12),
              child: Text(
                attribution,
                style: const TextStyle(color: mutedColor, fontSize: 12),
              ),
            ),
        ] else if (_onlineSearch.onlineError case final error?)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
            child: Text(error, style: const TextStyle(color: mutedColor)),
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
        color: active ? const Color(0x29a396fa) : const Color(0x44131b2e),
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          selected: active,
          leading: TrackArtwork(
            size: 41,
            path: localMatch?.coverPath,
            url: item.artworkUrl,
            radius: 12,
          ),
          title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            metaParts.join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: mutedColor),
          ),
          onTap: () => _playOnlineItem(item),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_resolvingKey == item.key)
                const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
              else if (localMatch != null || item.streamable)
                IconButton(
                  tooltip: localMatch != null ? 'Play offline copy' : 'Play',
                  onPressed: () => _playOnlineItem(item),
                  icon: const Icon(
                    Icons.play_arrow_rounded,
                    color: accentColor,
                  ),
                )
              else
                IconButton(
                  tooltip: 'Find full track',
                  icon: const Icon(Icons.search_rounded),
                  onPressed: () => _playOnlineItem(item),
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
                      : const Icon(Icons.download_rounded, color: cyanColor),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _settings() => ListView(
    children: [
      if (widget.account case final account?)
        ListTile(
          leading: const Icon(
            Icons.account_circle_outlined,
            color: accentColor,
          ),
          title: const Text('REVOLVIX account'),
          subtitle: Text(
            account.user?.email ?? 'Sign in to sync likes and resume points',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push<void>(
            context,
            MaterialPageRoute(builder: (_) => AccountPage(account: account)),
          ),
        ),
      if (widget.accountConfigurationError)
        const ListTile(
          leading: Icon(Icons.cloud_off_outlined),
          title: Text('Online account setup failed'),
          subtitle: Text('Check the configured server and secure storage.'),
        ),
      ListTile(
        leading: const Icon(Icons.dns_outlined, color: cyanColor),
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
      LiquidGlassContainer(
        effects: _effects,
        padding: const EdgeInsets.all(6),
        child: Column(
          children: [
            const ListTile(
              leading: Icon(Icons.palette_outlined, color: accentColor),
              title: Text(
                'Appearance',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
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

  Widget _trackList(List<LocalTrack> tracks, {required String empty}) {
    if (tracks.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            empty,
            textAlign: TextAlign.center,
            style: const TextStyle(color: mutedColor),
          ),
        ),
      );
    }
    return ListView.builder(
      itemCount: tracks.length,
      itemBuilder: (context, index) => _trackRow(tracks, index),
    );
  }

  Widget _trackRows(List<LocalTrack> tracks) => Column(
    children: List.generate(tracks.length, (index) => _trackRow(tracks, index)),
  );

  Widget _trackRow(List<LocalTrack> tracks, int index) {
    final track = tracks[index];
    return ListenableBuilder(
      listenable: playback,
      builder: (context, _) {
        final active = track.id == playback.current?.id;
        final sync = _sync;
        final cloudLiked = sync != null && sync.active;
        final liked = cloudLiked
            ? sync.isLiked(track.id)
            : _tracks.any((item) => item.id == track.id && item.liked);
        return Padding(
          padding: const EdgeInsets.only(bottom: 5),
          child: Material(
            color: active ? const Color(0x29a396fa) : const Color(0x44131b2e),
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              selected: active,
              leading: TrackArtwork(
                size: 41,
                path: track.coverPath,
                radius: 12,
              ),
              title: Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: track.detail.isEmpty
                  ? null
                  : Text(
                      track.detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: mutedColor),
                    ),
              onTap: () => active
                  ? playback.toggle()
                  : playback.playTracks(tracks, index),
              trailing: IconButton(
                tooltip: liked ? 'Remove from liked songs' : 'Like song',
                onPressed: sync?.status == SyncStatus.revoked
                    ? null
                    : () {
                        if (cloudLiked) {
                          sync.setFavorite(
                            TrackMetadata.fromLocal(track),
                            !liked,
                          );
                        } else {
                          library.setLiked(track.id, !liked);
                          setState(() => _tracks = library.tracks());
                        }
                      },
                icon: Icon(
                  liked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  size: 20,
                  color: accentColor,
                ),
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
    _search.dispose();
    super.dispose();
  }
}
