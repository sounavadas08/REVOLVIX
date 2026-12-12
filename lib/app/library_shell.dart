import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../design_system/liquid_glass.dart';
import '../features/library/local_library.dart';
import '../features/playback/playback_controller.dart';
import '../features/playback/player_view.dart';

enum _Page {
  home('Home', Icons.home_outlined, Icons.home_rounded),
  search('Search', Icons.search_rounded, Icons.search_rounded),
  library('Library', Icons.library_music_outlined, Icons.library_music_rounded),
  liked('Liked songs', Icons.favorite_border_rounded, Icons.favorite_rounded),
  settings('Settings', Icons.tune_rounded, Icons.tune_rounded);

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
  });

  final LocalLibrary library;
  final PlaybackController playback;
  final ui.FragmentProgram? program;

  @override
  State<LibraryShell> createState() => _LibraryShellState();
}

class _LibraryShellState extends State<LibraryShell> {
  final _search = TextEditingController();
  _Page _page = _Page.home;
  late bool _effects = widget.library.setting('effects') != 'off';
  late bool _reduceMotion = widget.library.setting('reduce-motion') == 'on';
  late List<LocalTrack> _tracks = widget.library.tracks();
  bool _importing = false;

  PlaybackController get playback => widget.playback;
  LocalLibrary get library => widget.library;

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
    if (playback.current == null) return;
    final view = ListenableBuilder(
      listenable: playback,
      builder: (context, _) => Stack(
        fit: StackFit.expand,
        children: [
          AmbientArtworkBackground(
            program: widget.program,
            artworkPath: playback.current?.coverPath,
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
                  artworkPath: playback.current?.coverPath,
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
                                  builder: (context, _) => Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      if (playback.error case final error?)
                                        Padding(
                                          padding: const EdgeInsets.all(8),
                                          child: Text(
                                            error,
                                            style: TextStyle(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .error,
                                            ),
                                          ),
                                        ),
                                      PlaybackDock(
                                        playback: playback,
                                        effects: _effects,
                                        openPlayer: () => _openPlayer(reduced),
                                      ),
                                    ],
                                  ),
                                ),
                                if (!wide) ...[
                                  const SizedBox(height: 8),
                                  _navigation(wide: false),
                                ],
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
    final destinations = wide ? _Page.values : _Page.values.take(4);
    final buttons = destinations.map((page) {
      final selected = _page == page;
      return Semantics(
        selected: selected,
        child: TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 48),
            padding: EdgeInsets.symmetric(
              horizontal: wide ? 12 : 4,
              vertical: 7,
            ),
            foregroundColor: selected ? textColor : mutedColor,
            backgroundColor: selected ? const Color(0x28b8a8ff) : null,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          onPressed: () => _navigate(page),
          child: Flex(
            direction: wide ? Axis.horizontal : Axis.vertical,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? page.selected : page.icon,
                color: selected ? accentColor : null,
                size: 20,
              ),
              if (wide) const SizedBox(width: 12),
              Text(
                !wide && page == _Page.liked ? 'Liked' : page.label,
                style: TextStyle(fontSize: wide ? 14 : 11),
              ),
            ],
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
    _Page.liked => _trackList(
      _tracks.where((track) => track.liked).toList(),
      empty: 'Tracks you like appear here.',
    ),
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
      final active = playback.current != null;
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

  Widget _searchView() {
    final query = _search.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _search,
          autofocus: true,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: 'Find tracks, artists or albums',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => setState(_search.clear),
                  ),
          ),
        ),
        const SizedBox(height: 15),
        Expanded(
          child: _trackList(
            query.isEmpty ? const [] : library.tracks(query: query),
            empty: query.isEmpty
                ? 'Search your offline library.'
                : 'No tracks match your search.',
          ),
        ),
      ],
    );
  }

  Widget _settings() => ListView(
    children: [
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
                tooltip:
                    _tracks.any((item) => item.id == track.id && item.liked)
                    ? 'Remove from liked songs'
                    : 'Like song',
                onPressed: () {
                  final liked = _tracks.any(
                    (item) => item.id == track.id && item.liked,
                  );
                  library.setLiked(track.id, !liked);
                  setState(() => _tracks = library.tracks());
                },
                icon: Icon(
                  _tracks.any((item) => item.id == track.id && item.liked)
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
    _search.dispose();
    super.dispose();
  }
}
