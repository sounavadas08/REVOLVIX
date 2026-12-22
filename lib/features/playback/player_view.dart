import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../../design_system/liquid_glass.dart';
import '../../design_system/music_components.dart';
import '../../design_system/music_motion.dart';
import '../../design_system/music_theme.dart';
import '../library/local_library.dart';
import '../library/playlist_sheets.dart';
import '../lyrics/lyrics_sheet.dart';
import 'playback_controller.dart';

String formatPosition(Duration value) {
  final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '${value.inMinutes.toString().padLeft(2, '0')}:$seconds';
}

Widget playerArtworkHero(bool enabled, Widget child) =>
    enabled ? Hero(tag: 'revolvix-player-artwork', child: child) : child;

typedef PlaybackDock = MiniPlayer;
typedef PlayerView = PlayerScreen;

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({
    super.key,
    required this.playback,
    required this.effects,
    required this.openPlayer,
    this.compact = false,
    this.sharedArtwork = false,
  }) : inline = false,
       minimize = false;

  const MiniPlayer.inline({
    super.key,
    required this.playback,
    required this.effects,
    required this.openPlayer,
    this.sharedArtwork = false,
    this.minimize = false,
  }) : inline = true,
       compact = true;

  final bool inline;
  final bool minimize;
  final PlaybackController playback;
  final bool effects;
  final VoidCallback openPlayer;
  final bool compact;
  final bool sharedArtwork;

  Widget _inlinePlayer(BuildContext context, String title) {
    final label = minimize ? 'Minimize Now Playing' : 'Open Now Playing';
    final total = playback.duration?.inMilliseconds ?? 0;
    final artwork = Tooltip(
      message: label,
      child: Semantics(
        label: title,
        button: true,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: openPlayer,
          child: SizedBox.square(
            dimension: 48,
            child: Stack(
              alignment: Alignment.center,
              children: [
                playerArtworkHero(
                  sharedArtwork,
                  ArtworkTransition(
                    track: playback.activeId,
                    child: TrackArtwork(
                      size: 42,
                      radius: 21,
                      path: playback.activeCoverPath,
                      url: playback.activeCoverUrl,
                    ),
                  ),
                ),
                Positioned.fill(
                  child: RepaintBoundary(
                    child: ExcludeSemantics(
                      child: StreamBuilder<Duration>(
                        stream: playback.player.positionStream,
                        initialData: playback.player.position,
                        builder: (context, snapshot) =>
                            CircularProgressIndicator(
                              value: total > 0
                                  ? ((snapshot.data ?? Duration.zero)
                                                .inMilliseconds /
                                            total)
                                        .clamp(0.0, 1.0)
                                  : 0,
                              strokeWidth: 1.5,
                              strokeCap: StrokeCap.round,
                              color: Theme.of(context).colorScheme.onSurface,
                              backgroundColor: Theme.of(context)
                                  .colorScheme
                                  .onSurface
                                  .withValues(alpha: .25),
                            ),
                      ),
                    ),
                  ),
                ),
                if (minimize)
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.black45,
                    ),
                    child: Icon(Icons.expand_more_rounded, color: Colors.white),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    return LiquidGlassContainer(
      strength: 0,
      opticalRim: true,
      blurSigma: 12,
      artworkPath: playback.activeCoverPath,
      artworkUrl: playback.activeCoverUrl,
      radius: MusicTheme.panel,
      effects: effects,
      padding: const EdgeInsets.all(4),
      child: Material(
        type: MaterialType.transparency,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            artwork,
            if (!minimize) ...[
              const SizedBox(width: 4),
              _PlayButton(playback: playback, size: 40),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!playback.hasTrack) return const SizedBox.shrink();
    final title = playback.activeTitle ?? 'Now Playing';
    if (inline) return _inlinePlayer(context, title);
    final artist = playback.activeArtist ?? '';

    final content = Row(
      children: [
        Expanded(
          child: Material(
            type: MaterialType.transparency,
            child: Tooltip(
              message: 'Open Now Playing',
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: openPlayer,
                child: Row(
                  children: [
                    playerArtworkHero(
                      sharedArtwork,
                      ArtworkTransition(
                        track: playback.activeId,
                        child: TrackArtwork(
                          size: compact ? 42 : 48,
                          path: playback.activeCoverPath,
                          url: playback.activeCoverUrl,
                          radius: compact ? 21 : 14,
                        ),
                      ),
                    ),
                    SizedBox(width: compact ? 10 : 12),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            semanticsLabel: compact && artist.isNotEmpty
                                ? '$title, $artist'
                                : null,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: compact ? 14 : 15,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                          if (!compact)
                            Text(
                              artist.isEmpty ? 'Now Playing' : artist,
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
                    if (!compact)
                      Icon(
                        Icons.expand_less_rounded,
                        size: 22,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        SizedBox(width: compact ? 6 : 10),
        if (!compact && MediaQuery.sizeOf(context).width >= 700)
          IconButton(
            tooltip: 'Previous',
            onPressed: playback.previous,
            icon: Icon(
              Icons.skip_previous_rounded,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        _PlayButton(playback: playback, size: compact ? 42 : 46),
        IconButton(
          tooltip: 'Next',
          onPressed: playback.hasNext ? playback.next : null,
          icon: Icon(
            compact ? Icons.fast_forward_rounded : Icons.skip_next_rounded,
            color: playback.hasNext
                ? Theme.of(context).colorScheme.onSurface
                : Theme.of(context).colorScheme.onSurface
                      .withValues(alpha: .36),
          ),
        ),
      ],
    );

    final shell = LiquidGlassContainer(
      strength: 0,
      opticalRim: true,
      artworkPath: playback.activeCoverPath,
      artworkUrl: playback.activeCoverUrl,
      effects: effects,
      radius: 28,
      blurSigma: 12,
      padding: compact
          ? const EdgeInsets.fromLTRB(6, 5, 4, 5)
          : const EdgeInsets.fromLTRB(10, 8, 12, 8),
      child: content,
    );

    if (!compact) return shell;
    return GestureDetector(
      onHorizontalDragEnd: (details) {
        final vx = details.primaryVelocity ?? 0;
        if (vx < -280 && playback.hasNext) {
          playback.next();
        } else if (vx > 280) {
          playback.previous();
        }
      },
      child: shell,
    );
  }
}

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.playback,
    required this.effects,
    this.library,
    this.isLiked = false,
    this.isLikedTrack,
    this.onToggleLike,
    this.onLibraryChanged,
    this.onNotice,
    this.onDownload,
    this.downloading = false,
    this.sharedArtwork = false,
    this.preview = false,
    this.bottomDock,
    this.lyricsDock,
  });

  final PlaybackController playback;
  final bool effects;
  final LocalLibrary? library;
  final bool isLiked;
  final bool Function(PlaybackController playback)? isLikedTrack;
  final VoidCallback? onToggleLike;
  final VoidCallback? onLibraryChanged;
  final void Function(String message)? onNotice;
  final VoidCallback? onDownload;
  final bool downloading;
  final bool sharedArtwork;
  final bool preview;
  final Widget? bottomDock;
  final Widget? lyricsDock;

  @override
  State<PlayerScreen> createState() => _PlayerViewState();
}

class _PlayerViewState extends State<PlayerScreen> {
  int _widePanelIndex = 0; // 0 = Queue, 1 = Lyrics

  bool get _currentLiked =>
      widget.isLikedTrack?.call(widget.playback) ?? widget.isLiked;

  String? _upgradedTrack;

  bool get _reduced =>
      widget.library?.setting('reduce-motion') == 'on' ||
      MediaQuery.disableAnimationsOf(context);

  void _openQueueSheet() {
    showGlassSheet(
      context: context,
      isScrollControlled: true,
      effects: widget.effects,
      reduced: _reduced,
      builder: (context) => SafeArea(
        top: false,
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .77,
          child: QueueSheet(playback: widget.playback),
        ),
      ),
    );
  }

  void _openLyricsSheet() {
    // Lyrics open for any active track — local or streaming. LRCLIB lookup
    // inside LyricsPanel covers remote tracks; the library instance is only
    // needed for saved/sidecar lyrics and settings.
    if (!widget.playback.hasTrack) {
      widget.onNotice?.call('Play a track to view its lyrics.');
      return;
    }
    final lib = widget.library;
    if (lib == null) {
      widget.onNotice?.call('Lyrics require an active local library.');
      return;
    }
    final duration = _reduced ? Duration.zero : MusicTheme.motion;
    Navigator.of(context).push<void>(
      PageRouteBuilder(
        transitionDuration: duration,
        reverseTransitionDuration: duration,
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
        pageBuilder: (_, _, _) => LyricsView(
          library: lib,
          playback: widget.playback,
          effects: widget.effects,
          preview: widget.preview,
          reduced: _reduced,
          bottomDock: widget.lyricsDock,
        ),
      ),
    );
  }

  Future<void> _openPlaylistPicker() async {
    final track = widget.playback.current;
    final lib = widget.library;
    if (lib == null || track == null) {
      widget.onNotice?.call(
        'Save or import an offline track first to add it to playlists.',
      );
      return;
    }
    await showAddToPlaylistSheet(
      context,
      library: lib,
      track: track,
      onChanged: widget.onLibraryChanged,
      onNotice: widget.onNotice,
    );
  }

  void _openControlsSheet() {
    showGlassSheet(
      context: context,
      useSafeArea: true,

      isScrollControlled: true,
      builder: (_) => SingleChildScrollView(
        child: AudioControlsSheet(playback: widget.playback),
      ),
    );
  }

  void _openMoreSheet() => showGlassSheet(
    context: context,
    centered: true,
    effects: widget.effects,
    reduced: _reduced,
    builder: (sheet) => SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 18, 10, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const SizedBox(width: 48),
                const Expanded(
                  child: Center(
                    child: Text('Options', style: MusicTheme.heading),
                  ),
                ),
                IconButton(
                  tooltip: 'Close options',
                  onPressed: () => Navigator.pop(sheet),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (widget.playback.radioSource != null) ...[
              ListTile(
                leading: const Icon(Icons.radio_rounded),
                title: const Text('Start Song Radio'),
                subtitle: const Text('Replace the queue with related songs'),
                onTap: widget.playback.radioLoading
                    ? null
                    : () async {
                        Navigator.pop(sheet);
                        widget.onNotice?.call('Finding related songs…');
                        final ok = await widget.playback.startRadio();
                        if (mounted && !ok) {
                          widget.onNotice?.call(
                            'Could not start radio for this song.',
                          );
                        }
                      },
              ),
              StatefulBuilder(
                builder: (context, update) => SwitchListTile(
                  title: const Text('Autoplay related songs'),
                  subtitle: const Text('When the queue ends'),
                  value: widget.playback.autoplayRadio,
                  onChanged: (value) => update(
                    () => widget.playback.library.saveSetting(
                      'autoplay-radio',
                      value ? 'on' : 'off',
                    ),
                  ),
                ),
              ),
            ],
            ListTile(
              leading: const Icon(Icons.bedtime_outlined),
              title: const Text('Sleep Timer'),
              onTap: () {
                Navigator.pop(sheet);
                _openSleepTimer();
              },
            ),
            ListTile(
              leading: const Icon(Icons.folder_open_rounded),
              title: Text(
                widget.downloading
                    ? 'Saving offline…'
                    : widget.playback.current != null
                    ? 'Download to Folder'
                    : 'Save to offline library',
              ),
              enabled:
                  !widget.downloading &&
                  (widget.playback.current != null ||
                      widget.onDownload != null),
              onTap: () {
                Navigator.pop(sheet);
                if (widget.playback.current != null) {
                  _copyToFolder();
                } else {
                  widget.onDownload?.call();
                }
              },
            ),
            if (widget.preview && widget.playback.current != null) ...[
              ListTile(
                leading: const Icon(Icons.high_quality_outlined),
                title: const Text('Upgrade Quality'),
                subtitle: const Text('Preview · Simulate a quality upgrade'),
                onTap: () {
                  Navigator.pop(sheet);
                  setState(() => _upgradedTrack = widget.playback.activeId);
                },
              ),
              ListTile(
                leading: const Icon(Icons.audio_file_outlined),
                title: const Text('Original Audio'),
                subtitle: const Text('Return to the preview track format'),
                onTap: () {
                  Navigator.pop(sheet);
                  setState(() => _upgradedTrack = null);
                },
              ),
            ],
            if (widget.playback.current != null && widget.library != null)
              ListTile(
                leading: const Icon(Icons.more_horiz_rounded),
                title: const Text('Library actions'),
                onTap: () {
                  Navigator.pop(sheet);
                  _openLibraryActions();
                },
              ),
          ],
        ),
      ),
    ),
  );

  void _openSleepTimer() => showGlassSheet(
    context: context,
    centered: true,
    effects: widget.effects,
    reduced: _reduced,
    builder: (sheet) => ListView(
      shrinkWrap: true,
      children: [
        const ListTile(title: Text('Sleep Timer', style: MusicTheme.heading)),
        for (final minutes in [0, 15, 30, 45, 60])
          ListTile(
            title: Text(minutes == 0 ? 'Off' : '$minutes minutes'),
            onTap: () {
              widget.playback.setSleepTimer(
                minutes == 0 ? null : Duration(minutes: minutes),
              );
              Navigator.pop(sheet);
            },
          ),
      ],
    ),
  );

  Future<void> _copyToFolder() async {
    final track = widget.playback.current;
    if (track == null) return;
    final safeTitle = track.title.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
    try {
      if (Platform.isAndroid) {
        final saved = await const MethodChannel('revolvix/local_export')
            .invokeMethod<bool>('save', {
              'path': track.path,
              'name': '$safeTitle${p.extension(track.path)}',
            });
        if (mounted && saved == true) _notify('Saved ${track.title}');
        return;
      }
      final location = await getSaveLocation(
        suggestedName: '$safeTitle${p.extension(track.path)}',
      );
      if (location == null) return;
      if (p.equals(track.path, location.path)) {
        _notify('This track is already in that folder.');
        return;
      }
      await File(track.path).copy(location.path);
      if (mounted) _notify('Saved ${p.basename(location.path)}');
    } on Exception {
      if (mounted) {
        _notify('Could not save this track to the selected folder.');
      }
    }
  }

  void _notify(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger != null) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    } else {
      widget.onNotice?.call(message);
    }
  }

  Future<void> _openLibraryActions() async {
    final track = widget.playback.current;
    final library = widget.library;
    if (track == null || library == null) return;
    // queueContext: show actions sheet with the current queue entries (or just
    // the current track if the queue is empty). The sheet may add/remove from
    // the queue; callers refresh after close.
    await showTrackActionsSheet(
      context,
      track: track,
      queueContext: [track],
      indexInContext: 0,
      library: library,
      playback: widget.playback,
      isLiked: _currentLiked,
      onToggleLike: widget.onToggleLike ?? () {},
      onOpenLyrics: _openLyricsSheet,
      onLibraryChanged: widget.onLibraryChanged,
      onNotice: widget.onNotice,
    );
  }

  @override
  Widget build(BuildContext context) {
    final playback = widget.playback;
    final effects = widget.effects;
    return ListenableBuilder(
      listenable: playback,
      builder: (context, _) {
        if (!playback.hasTrack) {
          return const Center(child: Text('Select a track to play.'));
        }
        final title = playback.activeTitle ?? 'Now Playing';
        final detail = playback.activeArtist ?? '';
        final liked = _currentLiked;

        return SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 760;
              final playerHeight =
                  constraints.maxHeight - (widget.bottomDock == null ? 0 : 74);
              final artSize = wide
                  ? (constraints.maxHeight * .45).clamp(220.0, 380.0)
                  : (constraints.maxWidth - 44)
                        .clamp(150.0, (playerHeight - 405).clamp(150.0, 420.0))
                        .toDouble();

              final controls = SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: wide ? 28 : 22,
                  vertical: wide ? 18 : 6,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: ArtworkDrag(
                            reduced: _reduced,
                            onVerticalDragEnd: wide
                                ? null
                                : (details) {
                                    if ((details.primaryVelocity ?? 0) > 220) {
                                      Navigator.pop(context);
                                    }
                                  },
                            onHorizontalDragEnd: (details) {
                              final vx = details.primaryVelocity ?? 0;
                              if (vx < -300 && playback.hasNext) {
                                playback.next();
                              } else if (vx > 300) {
                                playback.previous();
                              }
                            },
                            child: AnimatedScale(
                              duration: _reduced
                                  ? Duration.zero
                                  : const Duration(milliseconds: 420),
                              curve: Curves.easeOutCubic,
                              scale: playback.playing ? 1 : .935,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(28),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Color(0x66000000),
                                      blurRadius: 34,
                                      offset: Offset(0, 18),
                                    ),
                                  ],
                                ),
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    playerArtworkHero(
                                      widget.sharedArtwork && !wide,
                                      ArtworkTransition(
                                        track: playback.activeId,
                                        child: TrackArtwork(
                                          path: playback.activeCoverPath,
                                          url: playback.activeCoverUrl,
                                          size: artSize,
                                          radius: MusicTheme.panel,
                                        ),
                                      ),
                                    ),
                                    if (playback.busy ||
                                        playback.player.processingState ==
                                            ProcessingState.buffering)
                                      const DecoratedBox(
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: Colors.black54,
                                        ),
                                        child: Padding(
                                          padding: EdgeInsets.all(12),
                                          child: MusicWave(
                                            size: 36,
                                            color: Colors.white,
                                            label: 'Buffering',
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _MarqueeTitle(
                                    text: title,
                                    style: TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w700,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface,
                                      letterSpacing: -.3,
                                    ),
                                  ),
                                  if (detail.isNotEmpty) ...[
                                    const SizedBox(height: 3),
                                    Text(
                                      detail,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurface
                                            .withValues(alpha: .72),
                                        fontSize: 14,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            LiquidGlassButton(
                              tooltip: 'Track options',
                              size: 40,
                              effects: effects,
                              liveBlur: false,
                              onPressed: _openMoreSheet,
                              icon: Icon(
                                Icons.more_vert_rounded,
                                size: 20,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                        if (playback.error case final error?)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Text(
                              error,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        const SizedBox(height: 18),
                        RepaintBoundary(
                          child: _SeekBar(
                            playback: playback,
                            formatLabel:
                                _upgradedTrack != null &&
                                    _upgradedTrack == playback.activeId
                                ? 'High Quality · Preview'
                                : playback.activeFormatLabel,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              tooltip: 'Previous',
                              onPressed: playback.previous,
                              icon: const Icon(Icons.fast_rewind_rounded),
                              iconSize: 38,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                            const SizedBox(width: 24),
                            _PlayButton(
                              playback: playback,
                              size: wide ? 68 : 84,
                            ),
                            const SizedBox(width: 24),
                            IconButton(
                              tooltip: 'Next',
                              onPressed: playback.hasNext
                                  ? playback.next
                                  : null,
                              icon: const Icon(Icons.fast_forward_rounded),
                              iconSize: 38,
                              color: playback.hasNext
                                  ? Theme.of(context).colorScheme.onSurface
                                  : Theme.of(context).colorScheme.onSurface
                                        .withValues(alpha: .35),
                            ),
                          ],
                        ),
                        const SizedBox(height: 22),
                        if (!wide)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              LiquidGlassButton(
                                tooltip: 'Lyrics',
                                size: 50,
                                effects: effects,
                                liveBlur: false,
                                onPressed: _openLyricsSheet,
                                icon: Icon(
                                  Icons.lyrics_outlined,
                                  size: 22,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface,
                                ),
                              ),
                              LiquidGlassButton(
                                tooltip: 'Add to playlist',
                                size: 50,
                                effects: effects,
                                liveBlur: false,
                                onPressed: _openPlaylistPicker,
                                icon: Icon(
                                  Icons.add_rounded,
                                  size: 24,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface,
                                ),
                              ),
                              LiquidGlassButton(
                                tooltip: 'Playback queue',
                                size: 50,
                                effects: effects,
                                liveBlur: false,
                                onPressed: _openQueueSheet,
                                icon: Icon(
                                  Icons.queue_music_rounded,
                                  size: 22,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface,
                                ),
                              ),
                              LiquidGlassButton(
                                tooltip: 'Audio controls',
                                size: 50,
                                effects: effects,
                                liveBlur: false,
                                onPressed: _openControlsSheet,
                                icon: Icon(
                                  Icons.tune_rounded,
                                  size: 22,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface,
                                ),
                              ),
                            ],
                          )
                        else ...[
                          _InlineSecondaryControls(
                            playback: playback,
                            onAddPlaylist: _openPlaylistPicker,
                          ),
                          Row(
                            children: [
                              Icon(
                                Icons.volume_up_outlined,
                                size: 19,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                              Expanded(child: _Volume(playback: playback)),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );

              final header = Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 4),
                child: Row(
                  children: [
                    if (widget.downloading)
                      const SizedBox.square(
                        dimension: 42,
                        child: Padding(
                          padding: EdgeInsets.all(10),
                          child: MusicWave(label: 'Downloading'),
                        ),
                      )
                    else if (!wide || playback.remoteCurrent != null)
                      LiquidGlassButton(
                        tooltip: 'Download',
                        size: 42,
                        effects: effects,
                        liveBlur: false,
                        onPressed:
                            widget.onDownload ??
                            (playback.current != null ? _copyToFolder : null),
                        icon: Icon(
                          Icons.download_rounded,
                          size: 24,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      )
                    else
                      const SizedBox(width: 42),
                    Expanded(
                      child: InkWell(
                        onTap: wide ? null : () => Navigator.of(context).pop(),
                        borderRadius: BorderRadius.circular(22),
                        child: Center(
                          child: Text(
                            'Now Playing',
                            style: TextStyle(
                              fontWeight: FontWeight.w500,
                              letterSpacing: 1.1,
                              fontSize: 15,
                              color: Theme.of(context).colorScheme.onSurface
                                  .withValues(alpha: .92),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (wide)
                      LiquidGlassButton(
                        tooltip: 'Close Now Playing',
                        size: 42,
                        effects: effects,
                        liveBlur: false,
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(
                          Icons.close_rounded,
                          size: 22,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      )
                    else
                      LiquidGlassButton(
                        tooltip: liked
                            ? 'Remove from liked songs'
                            : 'Like song',
                        size: 42,
                        effects: effects,
                        liveBlur: false,
                        onPressed: widget.onToggleLike,
                        icon: FavoriteGlyph(liked: liked, reduced: _reduced),
                      ),
                  ],
                ),
              );

              final body = Column(
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragEnd: wide
                        ? null
                        : (details) {
                            if ((details.primaryVelocity ?? 0) > 220) {
                              Navigator.pop(context);
                            }
                          },
                    child: header,
                  ),
                  Expanded(
                    child: wide
                        ? Row(
                            children: [
                              Expanded(child: controls),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: LiquidGlassContainer(
                                    effects: effects,
                                    child: _WideSidePanel(
                                      selected: _widePanelIndex,
                                      onChanged: (i) =>
                                          setState(() => _widePanelIndex = i),
                                      playback: playback,
                                      library: widget.library,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          )
                        : controls,
                  ),
                  if (!wide && widget.bottomDock != null) widget.bottomDock!,
                ],
              );

              if (wide) return body;
              return GestureDetector(
                onVerticalDragEnd: (details) {
                  if ((details.primaryVelocity ?? 0) > 480) {
                    Navigator.of(context).pop();
                  }
                },
                child: body,
              );
            },
          ),
        );
      },
    );
  }
}

class _WideSidePanel extends StatelessWidget {
  const _WideSidePanel({
    required this.selected,
    required this.onChanged,
    required this.playback,
    this.library,
  });

  final int selected;
  final ValueChanged<int> onChanged;
  final PlaybackController playback;
  final LocalLibrary? library;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
        child: Row(
          children: [
            ChoiceChip(
              label: const Text('Queue'),
              selected: selected == 0,
              onSelected: (_) => onChanged(0),
            ),
            const SizedBox(width: 8),
            if (library != null)
              ChoiceChip(
                label: const Text('Lyrics'),
                selected: selected == 1,
                onSelected: (_) => onChanged(1),
              ),
          ],
        ),
      ),
      Expanded(
        child: selected == 1 && library != null
            ? LyricsPanel(library: library!, playback: playback, embedded: true)
            : QueueSheet(playback: playback, embedded: true),
      ),
    ],
  );
}

class _InlineSecondaryControls extends StatelessWidget {
  const _InlineSecondaryControls({
    required this.playback,
    required this.onAddPlaylist,
  });

  final PlaybackController playback;
  final VoidCallback onAddPlaylist;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 4,
    children: [
      IconButton(
        tooltip: playback.player.shuffleModeEnabled
            ? 'Shuffle on'
            : 'Shuffle off',
        isSelected: playback.player.shuffleModeEnabled,
        onPressed: playback.shuffle,
        icon: const Icon(Icons.shuffle_rounded),
        selectedIcon: Icon(
          Icons.shuffle_rounded,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
      IconButton(
        tooltip: switch (playback.player.loopMode) {
          LoopMode.off => 'Repeat off',
          LoopMode.all => 'Repeat queue',
          LoopMode.one => 'Repeat track',
        },
        onPressed: playback.repeat,
        color: playback.player.loopMode == LoopMode.off
            ? null
            : Theme.of(context).colorScheme.primary,
        icon: Icon(
          playback.player.loopMode == LoopMode.one
              ? Icons.repeat_one
              : Icons.repeat,
        ),
      ),
      StreamBuilder<double>(
        stream: playback.player.speedStream,
        initialData: playback.player.speed,
        builder: (context, value) => PopupMenuButton<double>(
          tooltip: 'Playback speed',
          onSelected: playback.speed,
          itemBuilder: (context) => [0.75, 1.0, 1.25, 1.5, 2.0]
              .map(
                (speed) => PopupMenuItem(value: speed, child: Text('$speed×')),
              )
              .toList(),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text('${value.data}×'),
          ),
        ),
      ),
      IconButton(
        tooltip: 'Add to playlist',
        onPressed: onAddPlaylist,
        icon: const Icon(Icons.playlist_add_rounded),
      ),
    ],
  );
}

class AudioControlsSheet extends StatelessWidget {
  const AudioControlsSheet({super.key, required this.playback});

  final PlaybackController playback;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: playback,
    builder: (context, _) {
      final sleep = playback.sleepRemaining;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Audio & playback controls',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _ControlToggleTile(
                    icon: Icons.shuffle_rounded,
                    label: 'Shuffle',
                    active: playback.player.shuffleModeEnabled,
                    onTap: playback.shuffle,
                  ),
                  _ControlToggleTile(
                    icon: playback.player.loopMode == LoopMode.one
                        ? Icons.repeat_one_rounded
                        : Icons.repeat_rounded,
                    label: switch (playback.player.loopMode) {
                      LoopMode.off => 'Repeat off',
                      LoopMode.all => 'Repeat all',
                      LoopMode.one => 'Repeat one',
                    },
                    active: playback.player.loopMode != LoopMode.off,
                    onTap: playback.repeat,
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                'Playback speed',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 8),
              StreamBuilder<double>(
                stream: playback.player.speedStream,
                initialData: playback.player.speed,
                builder: (context, snapshot) {
                  final current = snapshot.data ?? 1.0;
                  return Wrap(
                    spacing: 8,
                    children: [0.75, 1.0, 1.25, 1.5, 2.0]
                        .map(
                          (rate) => ChoiceChip(
                            label: Text('$rate×'),
                            selected: (current - rate).abs() < 0.05,
                            onSelected: (_) => playback.speed(rate),
                          ),
                        )
                        .toList(),
                  );
                },
              ),
              const SizedBox(height: 16),
              Text(
                sleep == null
                    ? 'Sleep timer'
                    : 'Sleep timer (${sleep.inMinutes + 1} min left)',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Off'),
                    selected: sleep == null,
                    onSelected: (_) => playback.setSleepTimer(null),
                  ),
                  for (final mins in const [15, 30, 45, 60])
                    ChoiceChip(
                      label: Text('${mins}m'),
                      selected: false,
                      onSelected: (_) =>
                          playback.setSleepTimer(Duration(minutes: mins)),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Icon(
                    Icons.volume_up_outlined,
                    size: 20,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  Expanded(child: _Volume(playback: playback)),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _ControlToggleTile extends StatelessWidget {
  const _ControlToggleTile({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: FilledButton.tonalIcon(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          backgroundColor: active
              ? Theme.of(context).colorScheme.primary.withValues(alpha: .22)
              : Theme.of(context).colorScheme.surfaceContainerHigh,
          foregroundColor: active
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).colorScheme.onSurface,
          padding: const EdgeInsets.symmetric(vertical: 12),
        ),
        icon: Icon(icon),
        label: Text(label),
      ),
    ),
  );
}

class _MarqueeTitle extends StatelessWidget {
  const _MarqueeTitle({required this.text, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Text(text, maxLines: 1, style: style),
  );
}

class QueueSheet extends StatelessWidget {
  const QueueSheet({super.key, required this.playback, this.embedded = false});

  final PlaybackController playback;
  final bool embedded;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: playback,
    builder: (context, _) {
      final queue = playback.queue;
      final start = ((playback.index ?? -1) + 1).clamp(0, queue.length);
      final next = queue.skip(start).toList();
      return Padding(
        padding: const EdgeInsets.fromLTRB(13, 9, 13, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              title: const Text('Queue', style: MusicTheme.heading),
              subtitle: Text(
                '${next.length} ${next.length == 1 ? 'track' : 'tracks'} in queue',
              ),
              trailing: embedded
                  ? null
                  : LiquidGlassButton(
                      tooltip: 'Close queue',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
            ),
            Expanded(
              child: ReorderableListView.builder(
                header: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (playback.hasTrack) ...[
                      const _QueueLabel('Now Playing'),
                      SongRow(
                        title: playback.activeTitle ?? '',
                        artist: playback.activeArtist ?? '',
                        active: true,
                        artwork: TrackArtwork(
                          size: 44,
                          path: playback.activeCoverPath,
                          url: playback.activeCoverUrl,
                        ),
                        actions: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: playback.playing
                              ? const MusicWave(label: 'Playing')
                              : Text(
                                  'Paused',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ),
                    ],
                    const _QueueLabel('Next Up'),
                    if (next.isEmpty)
                      const ListTile(title: Text('No upcoming tracks.')),
                  ],
                ),
                buildDefaultDragHandles: false,
                itemCount: next.length,
                onReorderItem: (old, next) =>
                    playback.move(start + old, start + next),
                itemBuilder: (context, index) {
                  final entry = next[index];
                  // Swipe left on a queued track to remove it from the queue.
                  return Dismissible(
                    key: ValueKey((entry.id, start + index)),
                    direction: DismissDirection.endToStart,
                    onDismissed: (_) {
                      playback.removeFromQueue(start + index);
                    },
                    background: Container(
                      color: const Color(0xFFB3261E),
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.symmetric(horizontal: 22),
                      child: const Icon(
                        Icons.playlist_remove_rounded,
                        color: Colors.white,
                      ),
                    ),
                    child: SongRow(
                      key: ValueKey((entry.id, start + index)),
                      title: entry.title,
                      artist: entry.artist,
                      artwork: TrackArtwork(
                        size: 44,
                        path: entry.coverPath,
                        url: entry.coverUrl,
                      ),
                      onTap: () {
                        if (!embedded) Navigator.pop(context);
                        playback.select(start + index);
                      },
                      leading: ReorderableDragStartListener(
                        index: index,
                        enabled: !playback.busy,
                        child: const Padding(
                          padding: EdgeInsets.all(10),
                          child: Icon(
                            Icons.drag_indicator_rounded,
                            semanticLabel: 'Reorder track',
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _QueueLabel extends StatelessWidget {
  const _QueueLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 15, 8, 7),
    child: Text(
      label,
      style: MusicTheme.caption(context).copyWith(fontWeight: FontWeight.w700),
    ),
  );
}

class _SeekBar extends StatefulWidget {
  const _SeekBar({required this.playback, required this.formatLabel});

  final PlaybackController playback;
  final String formatLabel;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _scrub;

  @override
  Widget build(BuildContext context) {
    final total = widget.playback.duration ?? Duration.zero;
    final max = total.inMilliseconds.toDouble();
    return StreamBuilder<Duration>(
      stream: widget.playback.player.positionStream,
      initialData: widget.playback.player.position,
      builder: (context, snapshot) {
        final position =
            (_scrub ??
                    (snapshot.data ?? Duration.zero).inMilliseconds.toDouble())
                .clamp(0.0, max);
        return Column(
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                if (max > 0 && position > 0)
                  Positioned.fill(
                    left: 6,
                    right: 6,
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FractionallySizedBox(
                        widthFactor: position / max,
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            boxShadow: [
                              BoxShadow(
                                color: Colors.white54,
                                blurRadius: 6,
                                spreadRadius: 0,
                              ),
                            ],
                          ),
                          child: SizedBox(height: 3, width: double.infinity),
                        ),
                      ),
                    ),
                  ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    activeTrackColor: Theme.of(context).colorScheme.onSurface,
                    inactiveTrackColor: Theme.of(context).colorScheme.onSurface
                        .withValues(alpha: .14),
                    thumbColor: Theme.of(context).colorScheme.onSurface,
                    overlayColor: const Color(0x28ffffff),
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 5,
                    ),
                    trackShape: const RoundedRectSliderTrackShape(),
                  ),
                  child: Slider(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 13,
                    ),
                    value: position,
                    max: max > 0 ? max : 1,
                    onChanged: max <= 0
                        ? null
                        : (value) => setState(() => _scrub = value),
                    onChangeEnd: (value) async {
                      await widget.playback.seek(
                        Duration(milliseconds: value.round()),
                      );
                      if (mounted) setState(() => _scrub = null);
                    },
                    semanticFormatterCallback: (value) =>
                        formatPosition(Duration(milliseconds: value.round())),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    formatPosition(Duration(milliseconds: position.round())),
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurface
                          .withValues(alpha: .72),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.onSurface
                          .withValues(alpha: .11),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: MusicTheme.rim),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.graphic_eq_rounded, size: 13),
                          const SizedBox(width: 4),
                          Text(
                            widget.formatLabel,
                            style: MusicTheme.caption(context)
                                .copyWith(fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Text(
                    max > 0
                        ? '-${formatPosition(total - Duration(milliseconds: position.round()))}'
                        : '–:––',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurface
                          .withValues(alpha: .72),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Volume extends StatelessWidget {
  const _Volume({required this.playback});

  final PlaybackController playback;

  @override
  Widget build(BuildContext context) => StreamBuilder<double>(
    stream: playback.player.volumeStream,
    initialData: playback.player.volume,
    builder: (context, snapshot) => Slider(
      value: (snapshot.data ?? 1).clamp(0.0, 1.0),
      onChanged: playback.volume,
      semanticFormatterCallback: (value) =>
          'Volume ${(value * 100).round()} percent',
    ),
  );
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.playback, required this.size});

  final PlaybackController playback;
  final double size;

  @override
  Widget build(BuildContext context) => IconButton.filled(
    tooltip: playback.playing ? 'Pause' : 'Play',
    onPressed: playback.busy ? null : playback.toggle,
    style: IconButton.styleFrom(
      fixedSize: Size.square(size),
      backgroundColor: Theme.of(context).colorScheme.onSurface,
      foregroundColor: Theme.of(context).colorScheme.surface,
      disabledBackgroundColor: Theme.of(context).colorScheme.onSurface
          .withValues(alpha: .65),
      disabledForegroundColor: Theme.of(context).colorScheme.surface,
    ),
    icon:
        playback.player.processingState == ProcessingState.loading ||
            playback.player.processingState == ProcessingState.buffering
        ? MusicWave(
            size: size * .42,
            color: Theme.of(context).colorScheme.surface,
            label: 'Buffering',
          )
        : TransportGlyph(
            playing: playback.playing,
            size: size * .52,
            color: Theme.of(context).colorScheme.surface,
          ),
  );
}
