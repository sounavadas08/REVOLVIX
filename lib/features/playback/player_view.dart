import 'dart:async';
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

  Widget _glassActionButton({
    required BuildContext context,
    required String tooltip,
    required Widget icon,
    required VoidCallback? onPressed,
    double size = 46,
  }) {
    final light = Theme.of(context).brightness == Brightness.light;
    final fill = light
        ? const Color(0x8cffffff)
        : const Color(0x28ffffff);
    final border = light
        ? const Color(0x18222123)
        : const Color(0x1effffff);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: fill,
        shape: CircleBorder(side: BorderSide(color: border, width: .8)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          customBorder: const CircleBorder(),
          child: SizedBox.square(
            dimension: size,
            child: Center(child: icon),
          ),
        ),
      ),
    );
  }

  Widget _playerHeaderRow(
    BuildContext context, {
    required bool wide,
    required bool liked,
    required bool overlay,
  }) {
    final onSurface = overlay
        ? Colors.white
        : Theme.of(context).colorScheme.onSurface;
    final light = Theme.of(context).brightness == Brightness.light;
    final btnFill = overlay
        ? const Color(0x3a141416)
        : (light ? const Color(0x8cffffff) : const Color(0x28ffffff));
    final btnBorder = overlay
        ? const Color(0x24ffffff)
        : (light ? const Color(0x18222123) : const Color(0x1effffff));
    Widget circleBtn({
      required String tooltip,
      required VoidCallback? onPressed,
      required Widget icon,
      double size = 42,
    }) => Tooltip(
      message: tooltip,
      child: Material(
        color: btnFill,
        shape: CircleBorder(side: BorderSide(color: btnBorder, width: .8)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          customBorder: const CircleBorder(),
          child: SizedBox.square(
            dimension: size,
            child: Center(child: icon),
          ),
        ),
      ),
    );
    return Row(
      children: [
        circleBtn(
          tooltip: wide ? 'Close Now Playing' : 'Dismiss player',
          onPressed: () => Navigator.of(context).pop(),
          icon: Icon(
            Icons.arrow_downward_rounded,
            size: 21,
            color: onSurface,
          ),
        ),
        Expanded(
          child: InkWell(
            onTap: wide ? null : () => Navigator.of(context).pop(),
            borderRadius: BorderRadius.circular(22),
            child: Center(
              child: Text(
                'Now Playing',
                style: TextStyle(
                  fontWeight: FontWeight.w500,
                  letterSpacing: .3,
                  fontSize: 15,
                  color: onSurface.withValues(alpha: .94),
                  shadows: overlay
                      ? const [
                          Shadow(
                            color: Color(0x80000000),
                            blurRadius: 10,
                          ),
                        ]
                      : null,
                ),
              ),
            ),
          ),
        ),
        circleBtn(
          tooltip: liked ? 'Remove from liked songs' : 'Like song',
          onPressed: widget.onToggleLike,
          icon: IconTheme(
            data: IconThemeData(color: onSurface),
            child: FavoriteGlyph(liked: liked, reduced: _reduced),
          ),
        ),
      ],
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
        final light = Theme.of(context).brightness == Brightness.light;
        final onSurface = Theme.of(context).colorScheme.onSurface;

        return SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 760;
              final playerHeight =
                  constraints.maxHeight - (widget.bottomDock == null ? 0 : 74);
              final artSize = wide
                  ? (constraints.maxHeight * .46).clamp(220.0, 390.0)
                  : (constraints.maxWidth - 28)
                        .clamp(180.0, (playerHeight - 332).clamp(180.0, 460.0))
                        .toDouble();

              final artStack = ArtworkDrag(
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
                  scale: playback.playing ? 1 : .95,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: light ? .20 : .46,
                          ),
                          blurRadius: 34,
                          offset: const Offset(0, 16),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: SizedBox.square(
                        dimension: artSize,
                        child: Stack(
                          fit: StackFit.expand,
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
                                  radius: 24,
                                ),
                              ),
                            ),
                            if (!wide)
                              Positioned(
                                top: 0,
                                left: 0,
                                right: 0,
                                height: 76,
                                child: IgnorePointer(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Colors.black.withValues(alpha: .50),
                                          Colors.transparent,
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (playback.busy ||
                                playback.player.processingState ==
                                    ProcessingState.buffering)
                              const Center(
                                child: DecoratedBox(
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
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );

              final controls = SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: wide ? 28 : 14,
                  vertical: wide ? 16 : 6,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: wide ? 440 : 520),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!wide)
                          Center(
                            child: SizedBox(
                              width: artSize,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  artStack,
                                  Positioned(
                                    top: 6,
                                    left: 6,
                                    right: 6,
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onVerticalDragEnd: (details) {
                                        if ((details.primaryVelocity ?? 0) >
                                            220) {
                                          Navigator.pop(context);
                                        }
                                      },
                                      child: _playerHeaderRow(
                                        context,
                                        wide: false,
                                        liked: liked,
                                        overlay: true,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else
                          Center(child: artStack),
                        SizedBox(height: wide ? 22 : 24),
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: wide ? 0 : 8,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _MarqueeTitle(
                                      text: title,
                                      reduced: _reduced,
                                      style: TextStyle(
                                        fontSize: wide ? 25 : 24,
                                        fontWeight: FontWeight.w600,
                                        color: onSurface,
                                        letterSpacing: -.3,
                                      ),
                                    ),
                                    if (detail.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        detail,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: onSurface.withValues(
                                            alpha: .76,
                                          ),
                                          fontSize: 15,
                                          fontWeight: FontWeight.w400,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              _glassActionButton(
                                context: context,
                                tooltip: 'Track options',
                                size: 42,
                                onPressed: _openMoreSheet,
                                icon: Icon(
                                  Icons.more_vert_rounded,
                                  size: 20,
                                  color: onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (playback.error case final error?)
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              wide ? 0 : 8,
                              10,
                              wide ? 0 : 8,
                              0,
                            ),
                            child: Text(
                              error,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        SizedBox(height: wide ? 20 : 22),
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: wide ? 0 : 8,
                          ),
                          child: RepaintBoundary(
                            child: _SeekBar(
                              playback: playback,
                              formatLabel:
                                  _upgradedTrack != null &&
                                      _upgradedTrack == playback.activeId
                                  ? 'High Quality · Preview'
                                  : playback.activeFormatLabel,
                            ),
                          ),
                        ),
                        SizedBox(height: wide ? 18 : 26),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              tooltip: 'Previous',
                              onPressed: playback.previous,
                              icon: const Icon(Icons.fast_rewind_rounded),
                              iconSize: 40,
                              color: onSurface,
                            ),
                            SizedBox(width: wide ? 28 : 34),
                            _PlayButton(
                              playback: playback,
                              size: wide ? 72 : 78,
                            ),
                            SizedBox(width: wide ? 28 : 34),
                            IconButton(
                              tooltip: 'Next',
                              onPressed: playback.hasNext
                                  ? playback.next
                                  : null,
                              icon: const Icon(Icons.fast_forward_rounded),
                              iconSize: 40,
                              color: playback.hasNext
                                  ? onSurface
                                  : onSurface.withValues(alpha: .35),
                            ),
                          ],
                        ),
                        SizedBox(height: wide ? 20 : 26),
                        if (!wide)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _glassActionButton(
                                context: context,
                                tooltip: 'Lyrics',
                                size: 52,
                                onPressed: _openLyricsSheet,
                                icon: Icon(
                                  Icons.speaker_notes_outlined,
                                  size: 21,
                                  color: onSurface,
                                ),
                              ),
                              const SizedBox(width: 16),
                              _glassActionButton(
                                context: context,
                                tooltip: 'Add to playlist',
                                size: 52,
                                onPressed: _openPlaylistPicker,
                                icon: Icon(
                                  Icons.add_rounded,
                                  size: 25,
                                  color: onSurface,
                                ),
                              ),
                              const SizedBox(width: 16),
                              _glassActionButton(
                                context: context,
                                tooltip: 'Playback queue',
                                size: 52,
                                onPressed: _openQueueSheet,
                                icon: Icon(
                                  Icons.format_list_bulleted_rounded,
                                  size: 23,
                                  color: onSurface,
                                ),
                              ),
                              const SizedBox(width: 16),
                              _glassActionButton(
                                context: context,
                                tooltip: 'Audio controls',
                                size: 52,
                                onPressed: _openControlsSheet,
                                icon: Icon(
                                  Icons.tune_rounded,
                                  size: 22,
                                  color: onSurface,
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

              final header = wide
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                      child: _playerHeaderRow(
                        context,
                        wide: true,
                        liked: liked,
                        overlay: false,
                      ),
                    )
                  : const SizedBox.shrink();

              final sideFill = light
                  ? const Color(0xaafffaf0)
                  : const Color(0x460e1015);
              final sideBorder = light
                  ? const Color(0x18222123)
                  : const Color(0x20ffffff);

              final body = Column(
                children: [
                  if (wide) header,
                  Expanded(
                    child: wide
                        ? Row(
                            children: [
                              Expanded(child: controls),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    0,
                                    10,
                                    20,
                                    20,
                                  ),
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: sideFill,
                                      borderRadius: BorderRadius.circular(24),
                                      border: Border.all(
                                        color: sideBorder,
                                        width: .9,
                                      ),
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(24),
                                      child: _WideSidePanel(
                                        selected: _widePanelIndex,
                                        onChanged: (i) =>
                                            setState(() => _widePanelIndex = i),
                                        playback: playback,
                                        library: widget.library,
                                        effects: effects,
                                        reduced: _reduced,
                                      ),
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

class PanelSegmentTabs extends StatelessWidget {
  const PanelSegmentTabs({
    super.key,
    required this.selected,
    required this.onChanged,
    this.showLyrics = true,
  });

  final int selected;
  final ValueChanged<int> onChanged;
  final bool showLyrics;

  @override
  Widget build(BuildContext context) {
    final light = Theme.of(context).brightness == Brightness.light;
    final trackColor = light
        ? const Color(0x14222123)
        : const Color(0x22ffffff);
    final activeColor = light
        ? const Color(0xffffffff)
        : const Color(0x30ffffff);
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    Widget tab(int index, String label) {
      final active = selected == index;
      return Expanded(
        child: Material(
          color: active ? activeColor : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          elevation: active && light ? 1 : 0,
          shadowColor: const Color(0x1a000000),
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => onChanged(index),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 14),
              child: Center(
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    color: active ? onSurface : muted,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: light ? const Color(0x10222123) : const Color(0x14ffffff),
          width: .7,
        ),
      ),
      child: Row(
        children: [
          tab(0, 'Queue'),
          if (showLyrics) tab(1, 'Lyrics'),
        ],
      ),
    );
  }
}

class _WideSidePanel extends StatelessWidget {
  const _WideSidePanel({
    required this.selected,
    required this.onChanged,
    required this.playback,
    this.library,
    this.effects = true,
    this.reduced = false,
  });

  final int selected;
  final ValueChanged<int> onChanged;
  final PlaybackController playback;
  final LocalLibrary? library;
  final bool effects;
  final bool reduced;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: PanelSegmentTabs(
          selected: selected,
          onChanged: onChanged,
          showLyrics: library != null,
        ),
      ),
      Expanded(
        child: selected == 1 && library != null
            ? LyricsPanel(
                library: library!,
                playback: playback,
                embedded: true,
                effects: effects,
                reduced: reduced,
              )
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

class _MarqueeTitle extends StatefulWidget {
  const _MarqueeTitle({
    required this.text,
    required this.style,
    this.reduced = false,
  });

  final String text;
  final TextStyle style;
  final bool reduced;

  @override
  State<_MarqueeTitle> createState() => _MarqueeTitleState();
}

class _MarqueeTitleState extends State<_MarqueeTitle> {
  final _scroll = ScrollController();
  Timer? _timer;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _schedule());
  }

  @override
  void didUpdateWidget(covariant _MarqueeTitle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _timer?.cancel();
      if (_scroll.hasClients) _scroll.jumpTo(0);
      WidgetsBinding.instance.addPostFrameCallback((_) => _schedule());
    }
  }

  void _schedule([Duration delay = const Duration(seconds: 2)]) {
    _timer?.cancel();
    if (!mounted || widget.reduced) return;
    _timer = Timer(delay, _runStep);
  }

  Future<void> _runStep() async {
    if (_running || !mounted || widget.reduced || !_scroll.hasClients) return;
    final extent = _scroll.position.maxScrollExtent;
    if (extent <= 2) return;
    _running = true;
    try {
      final ms = (extent * 36).round().clamp(1800, 12000);
      await _scroll.animateTo(
        extent,
        duration: Duration(milliseconds: ms),
        curve: Curves.linear,
      );
      if (!mounted) return;
      _timer = Timer(const Duration(milliseconds: 1400), () {
        if (!mounted || !_scroll.hasClients) return;
        _scroll.jumpTo(0);
        _schedule();
      });
    } finally {
      _running = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ShaderMask(
    shaderCallback: (bounds) => const LinearGradient(
      stops: [0.0, 0.0, 0.94, 1.0],
      colors: [
        Colors.white,
        Colors.white,
        Colors.white,
        Colors.transparent,
      ],
    ).createShader(bounds),
    blendMode: BlendMode.dstIn,
    child: SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Padding(
        padding: const EdgeInsets.only(right: 16),
        child: Text(widget.text, maxLines: 1, style: widget.style),
      ),
    ),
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
      final light = Theme.of(context).brightness == Brightness.light;
      final onSurface = Theme.of(context).colorScheme.onSurface;
      final muted = Theme.of(context).colorScheme.onSurfaceVariant;
      final primary = Theme.of(context).colorScheme.primary;
      final queue = playback.queue;
      final start = ((playback.index ?? -1) + 1).clamp(0, queue.length);
      final next = queue.skip(start).toList();
      final countLabel =
          '${next.length} ${next.length == 1 ? 'track' : 'tracks'} in queue';
      return Padding(
        padding: EdgeInsets.fromLTRB(
          embedded ? 14 : 13,
          embedded ? 6 : 10,
          embedded ? 14 : 13,
          8,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!embedded)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                title: const Text('Queue', style: MusicTheme.heading),
                subtitle: Text(countLabel),
                trailing: LiquidGlassButton(
                  tooltip: 'Close queue',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 2, 4, 4),
                child: Text(
                  countLabel,
                  style: TextStyle(fontSize: 12.5, color: muted),
                ),
              ),
            Expanded(
              child: ReorderableListView.builder(
                header: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (playback.hasTrack) ...[
                      const _QueueLabel('Now Playing'),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: light
                              ? primary.withValues(alpha: .10)
                              : onSurface.withValues(alpha: .10),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: light
                                ? primary.withValues(alpha: .22)
                                : onSurface.withValues(alpha: .14),
                            width: .8,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              TrackArtwork(
                                size: 44,
                                radius: 10,
                                path: playback.activeCoverPath,
                                url: playback.activeCoverUrl,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      playback.activeTitle ?? '',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: MusicTheme.title.copyWith(
                                        color: onSurface,
                                      ),
                                    ),
                                    if ((playback.activeArtist ?? '').isNotEmpty)
                                      Text(
                                        playback.activeArtist!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color: muted,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                child: playback.playing
                                    ? MusicWave(
                                        label: 'Playing',
                                        color: primary,
                                      )
                                    : Text(
                                        'Paused',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: muted,
                                        ),
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const _QueueLabel('Next Up'),
                    if (next.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 14,
                        ),
                        child: Text(
                          'No upcoming tracks.',
                          style: TextStyle(fontSize: 13, color: muted),
                        ),
                      ),
                  ],
                ),
                buildDefaultDragHandles: false,
                itemCount: next.length,
                onReorderItem: (old, next) =>
                    playback.move(start + old, start + next),
                itemBuilder: (context, index) {
                  final entry = next[index];
                  return Dismissible(
                    key: ValueKey((entry.id, start + index)),
                    direction: DismissDirection.endToStart,
                    onDismissed: (_) {
                      playback.removeFromQueue(start + index);
                    },
                    background: Container(
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFB3261E),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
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
                        size: 42,
                        radius: 10,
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
                        child: Padding(
                          padding: const EdgeInsets.only(right: 6, left: 2),
                          child: Icon(
                            Icons.drag_indicator_rounded,
                            size: 18,
                            color: muted.withValues(alpha: .55),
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
    padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
    child: Text(
      label,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: .3,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

class _RingSliderThumbShape extends SliderComponentShape {
  const _RingSliderThumbShape({
    this.radius = 9,
    this.innerDotRadius = 2.6,
  });

  final double radius;
  final double innerDotRadius;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      Size.fromRadius(radius);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final outer = sliderTheme.thumbColor ?? Colors.white;
    final dotColor = sliderTheme.activeTrackColor == Colors.white
        ? const Color(0x993a3a3e)
        : const Color(0x99ffffff);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Colors.black.withValues(alpha: .22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawCircle(center, radius, Paint()..color = outer);
    canvas.drawCircle(center, innerDotRadius, Paint()..color = dotColor);
  }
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
    final dark = Theme.of(context).brightness == Brightness.dark;
    final onSurface = Theme.of(context).colorScheme.onSurface;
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
                if (dark && max > 0 && position > 0)
                  Positioned.fill(
                    left: 8,
                    right: 8,
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FractionallySizedBox(
                        widthFactor: position / max,
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            boxShadow: [
                              BoxShadow(
                                color: Colors.white38,
                                blurRadius: 8,
                                spreadRadius: 0,
                              ),
                            ],
                          ),
                          child: SizedBox(height: 5, width: double.infinity),
                        ),
                      ),
                    ),
                  ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 5,
                    activeTrackColor: onSurface,
                    inactiveTrackColor: onSurface.withValues(alpha: .20),
                    thumbColor: onSurface,
                    overlayColor: onSurface.withValues(alpha: .16),
                    thumbShape: const _RingSliderThumbShape(
                      radius: 8.5,
                      innerDotRadius: 2.5,
                    ),
                    trackShape: const RoundedRectSliderTrackShape(),
                  ),
                  child: Slider(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 10,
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
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    formatPosition(Duration(milliseconds: position.round())),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: onSurface.withValues(alpha: .72),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    widget.formatLabel,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: onSurface.withValues(alpha: .82),
                    ),
                  ),
                  Text(
                    max > 0 ? formatPosition(total) : '--:--',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: onSurface.withValues(alpha: .72),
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
