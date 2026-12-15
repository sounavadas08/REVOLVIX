import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../../design_system/liquid_glass.dart';
import '../library/local_library.dart';
import '../library/playlist_sheets.dart';
import '../lyrics/lyrics_sheet.dart';
import 'playback_controller.dart';

String formatPosition(Duration value) {
  final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '${value.inMinutes}:$seconds';
}

class PlaybackDock extends StatelessWidget {
  const PlaybackDock({
    super.key,
    required this.playback,
    required this.effects,
    required this.openPlayer,
    this.compact = false,
  });

  final PlaybackController playback;
  final bool effects;
  final VoidCallback openPlayer;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (!playback.hasTrack) return const SizedBox.shrink();
    final title = playback.activeTitle ?? 'Now Playing';
    final artist = playback.activeArtist ?? '';

    final content = Row(
      children: [
        Expanded(
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: openPlayer,
              child: Row(
                children: [
                  TrackArtwork(
                    size: compact ? 42 : 48,
                    path: playback.activeCoverPath,
                    url: playback.activeCoverUrl,
                    radius: compact ? 21 : 14,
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
      effects: effects,
      radius: 28,
      blurSigma: 20,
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

class PlayerView extends StatefulWidget {
  const PlayerView({
    super.key,
    required this.playback,
    required this.effects,
    this.library,
    this.isLiked = false,
    this.isLikedTrack,
    this.onToggleLike,
    this.onLibraryChanged,
    this.onNotice,
  });

  final PlaybackController playback;
  final bool effects;
  final LocalLibrary? library;
  final bool isLiked;
  final bool Function(PlaybackController playback)? isLikedTrack;
  final VoidCallback? onToggleLike;
  final VoidCallback? onLibraryChanged;
  final void Function(String message)? onNotice;

  @override
  State<PlayerView> createState() => _PlayerViewState();
}

class _PlayerViewState extends State<PlayerView> {
  int _widePanelIndex = 0; // 0 = Queue, 1 = Lyrics

  bool get _currentLiked =>
      widget.isLikedTrack?.call(widget.playback) ?? widget.isLiked;

  void _openQueueSheet() {
    showGlassSheet(
      context: context,
      useSafeArea: true,

      builder: (_) => _Queue(playback: widget.playback),
    );
  }

  void _openLyricsSheet() {
    final lib = widget.library;
    if (lib == null) {
      widget.onNotice?.call('Lyrics require an active local library.');
      return;
    }
    showGlassSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,

      builder: (_) => SizedBox(
        height: MediaQuery.sizeOf(context).height * .76,
        child: LyricsPanel(library: lib, playback: widget.playback),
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

      builder: (_) => _AudioControlsSheet(playback: widget.playback),
    );
  }

  Future<void> _openMoreSheet() async {
    final track = widget.playback.current;
    final lib = widget.library;
    if (track != null && lib != null) {
      await showTrackActionsSheet(
        context,
        track: track,
        queueContext: widget.playback.queue.isEmpty
            ? [track]
            : widget.playback.queue,
        indexInContext: widget.playback.index ?? 0,
        library: lib,
        playback: widget.playback,
        isLiked: _currentLiked,
        onToggleLike: widget.onToggleLike ?? () {},
        onOpenLyrics: _openLyricsSheet,
        onLibraryChanged: widget.onLibraryChanged,
        onNotice: widget.onNotice,
      );
      return;
    }
    _openControlsSheet();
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
        final detail = playback.activeSubtitle;
        final liked = _currentLiked;

        return SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 760;
              final artSize = wide
                  ? 285.0
                  : (constraints.maxWidth * .84).clamp(200.0, 348.0).toDouble();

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
                          child: GestureDetector(
                            onHorizontalDragEnd: (details) {
                              final vx = details.primaryVelocity ?? 0;
                              if (vx < -300 && playback.hasNext) {
                                playback.next();
                              } else if (vx > 300) {
                                playback.previous();
                              }
                            },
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
                              child: ShaderMask(
                                blendMode: BlendMode.dstIn,
                                shaderCallback: (bounds) => LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.white,
                                    wide ? Colors.white : Colors.transparent,
                                  ],
                                  stops: const [.72, 1],
                                ).createShader(bounds),
                                child: TrackArtwork(
                                  path: playback.activeCoverPath,
                                  url: playback.activeCoverUrl,
                                  size: artSize,
                                  radius: 28,
                                ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: wide ? 22 : 28),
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
                                      fontSize: 22,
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
                        _SeekBar(
                          playback: playback,
                          formatLabel: playback.activeFormatLabel,
                        ),
                        const SizedBox(height: 22),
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
                              size: wide ? 68 : 78,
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
                        const SizedBox(height: 26),
                        if (!wide)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              LiquidGlassButton(
                                tooltip: 'Lyrics',
                                size: 50,
                                effects: effects,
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
                    if (!wide)
                      LiquidGlassButton(
                        tooltip: 'Close Now Playing',
                        size: 42,
                        effects: effects,
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(
                          Icons.arrow_downward_rounded,
                          size: 24,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      )
                    else
                      const SizedBox(width: 42),
                    Expanded(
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
                    if (wide)
                      LiquidGlassButton(
                        tooltip: 'Close Now Playing',
                        size: 42,
                        effects: effects,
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
                        active: liked,
                        tint: Theme.of(context).colorScheme.primary,
                        onPressed: widget.onToggleLike,
                        icon: Icon(
                          liked
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          size: 21,
                          color: liked
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                  ],
                ),
              );

              final body = Column(
                children: [
                  header,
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
            : _Queue(playback: playback),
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

class _AudioControlsSheet extends StatelessWidget {
  const _AudioControlsSheet({required this.playback});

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

class _Queue extends StatelessWidget {
  const _Queue({required this.playback});

  final PlaybackController playback;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: playback,
    builder: (context, _) {
      final queue = playback.queue;
      final seen = <String, int>{};
      return Column(
        children: [
          ListTile(
            leading: Icon(
              Icons.queue_music_rounded,
              color: Theme.of(context).colorScheme.primary,
            ),
            title: Text(
              'Playback queue',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          Expanded(
            child: queue.isEmpty
                ? Center(
                    child: Text(
                      'Queue is empty.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : ReorderableListView.builder(
                    itemCount: queue.length,
                    onReorderItem: playback.move,
                    buildDefaultDragHandles: false,
                    itemBuilder: (context, i) {
                      final track = queue[i];
                      final count = (seen[track.id] ?? 0) + 1;
                      seen[track.id] = count;
                      return ListTile(
                        key: ValueKey('${track.id}#$count'),
                        leading: TrackArtwork(
                          size: 39,
                          path: track.coverPath,
                          radius: 12,
                        ),
                        selected: i == playback.index,
                        title: Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: track.artist.isEmpty
                            ? null
                            : Text(track.artist, maxLines: 1),
                        onTap: () => playback.select(i),
                        trailing: ReorderableDragStartListener(
                          index: i,
                          enabled: !playback.busy,
                          child: const Padding(
                            padding: EdgeInsets.all(12),
                            child: Icon(
                              Icons.drag_indicator,
                              semanticLabel: 'Reorder track',
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      );
    },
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
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4.5,
                activeTrackColor: Theme.of(context).colorScheme.onSurface,
                inactiveTrackColor: Theme.of(context).colorScheme.onSurface
                    .withValues(alpha: .14),
                thumbColor: Theme.of(context).colorScheme.onSurface,
                overlayColor: const Color(0x28ffffff),
                thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: 6.5,
                ),
                trackShape: const RoundedRectSliderTrackShape(),
              ),
              child: Slider(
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
                  Text(
                    widget.formatLabel,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurface
                          .withValues(alpha: .72),
                      fontWeight: FontWeight.w500,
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
    icon: Icon(
      playback.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
      size: size * .52,
    ),
  );
}
