import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../../design_system/liquid_glass.dart';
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
  });

  final PlaybackController playback;
  final bool effects;
  final VoidCallback openPlayer;

  @override
  Widget build(BuildContext context) {
    if (!playback.hasTrack) return const SizedBox.shrink();
    final title = playback.activeTitle ?? 'Now Playing';
    final artist = playback.activeArtist ?? '';
    return LiquidGlassContainer(
      effects: effects,
      radius: 27,
      padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: openPlayer,
              child: Row(
                children: [
                  TrackArtwork(
                    size: 48,
                    path: playback.activeCoverPath,
                    url: playback.activeCoverUrl,
                    radius: 14,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          artist.isEmpty ? 'Now Playing' : artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: mutedColor,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.expand_less_rounded,
                    size: 22,
                    color: mutedColor,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          if (MediaQuery.sizeOf(context).width >= 700)
            IconButton(
              tooltip: 'Previous',
              onPressed: playback.previous,
              icon: const Icon(Icons.skip_previous_rounded),
            ),
          _PlayButton(playback: playback, size: 46),
          IconButton(
            tooltip: 'Next',
            onPressed: playback.player.hasNext ? playback.next : null,
            icon: const Icon(Icons.skip_next_rounded),
          ),
        ],
      ),
    );
  }
}

class PlayerView extends StatelessWidget {
  const PlayerView({super.key, required this.playback, required this.effects});

  final PlaybackController playback;
  final bool effects;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: playback,
    builder: (context, _) {
      if (!playback.hasTrack) {
        return const Center(child: Text('Select a track to play.'));
      }
      final title = playback.activeTitle ?? 'Now Playing';
      final detail = playback.activeSubtitle;
      return SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 760;
            final controls = SingleChildScrollView(
              padding: EdgeInsets.all(wide ? 28 : 20),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 410),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: LayoutBuilder(
                          builder: (context, box) => TrackArtwork(
                            path: playback.activeCoverPath,
                            url: playback.activeCoverUrl,
                            size: box.maxWidth
                                .clamp(1, wide ? 285 : 340)
                                .toDouble(),
                            radius: 31,
                          ),
                        ),
                      ),
                      const SizedBox(height: 23),
                      Text(
                        title,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      if (detail.isNotEmpty)
                        Text(
                          detail,
                          style: const TextStyle(color: mutedColor),
                        ),
                      if (playback.error case final error?)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            error,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      const SizedBox(height: 13),
                      _SeekBar(playback: playback),
                      const SizedBox(height: 16),
                      Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          IconButton(
                            tooltip: playback.player.shuffleModeEnabled
                                ? 'Shuffle on'
                                : 'Shuffle off',
                            isSelected: playback.player.shuffleModeEnabled,
                            onPressed: playback.shuffle,
                            icon: const Icon(Icons.shuffle_rounded),
                            selectedIcon: const Icon(
                              Icons.shuffle_rounded,
                              color: accentColor,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Previous',
                            onPressed: playback.previous,
                            icon: const Icon(Icons.skip_previous_rounded),
                            iconSize: 30,
                          ),
                          _PlayButton(playback: playback, size: 64),
                          IconButton(
                            tooltip: 'Next',
                            onPressed: playback.player.hasNext
                                ? playback.next
                                : null,
                            icon: const Icon(Icons.skip_next_rounded),
                            iconSize: 30,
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
                                : accentColor,
                            icon: Icon(
                              playback.player.loopMode == LoopMode.one
                                  ? Icons.repeat_one
                                  : Icons.repeat,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          const Icon(
                            Icons.volume_up_outlined,
                            size: 19,
                            color: mutedColor,
                          ),
                          Expanded(child: _Volume(playback: playback)),
                          StreamBuilder<double>(
                            stream: playback.player.speedStream,
                            initialData: playback.player.speed,
                            builder: (context, value) =>
                                PopupMenuButton<double>(
                                  tooltip: 'Playback speed',
                                  onSelected: playback.speed,
                                  itemBuilder: (context) =>
                                      [0.75, 1.0, 1.25, 1.5, 2.0]
                                          .map(
                                            (speed) => PopupMenuItem(
                                              value: speed,
                                              child: Text('$speed×'),
                                            ),
                                          )
                                          .toList(),
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Text('${value.data}×'),
                                  ),
                                ),
                          ),
                          if (!wide)
                            IconButton(
                              tooltip: 'Playback queue',
                              onPressed: () => showModalBottomSheet<void>(
                                context: context,
                                useSafeArea: true,
                                builder: (_) => _Queue(playback: playback),
                              ),
                              icon: const Icon(Icons.queue_music_rounded),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 10, 0),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Now Playing',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        tooltip: 'Close Now Playing',
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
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
                                  child: _Queue(playback: playback),
                                ),
                              ),
                            ),
                          ],
                        )
                      : controls,
                ),
              ],
            );
          },
        ),
      );
    },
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
      return Column(
        children: [
          const ListTile(
            leading: Icon(Icons.queue_music_rounded, color: accentColor),
            title: Text(
              'Playback queue',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          Expanded(
            child: ReorderableListView.builder(
              itemCount: queue.length,
              onReorderItem: playback.move,
              buildDefaultDragHandles: false,
              itemBuilder: (context, i) {
                final track = queue[i];
                return ListTile(
                  key: ValueKey(track.id),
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
  const _SeekBar({required this.playback});

  final PlaybackController playback;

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
            Slider(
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
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(formatPosition(Duration(milliseconds: position.round()))),
                Text(
                  formatPosition(total),
                  style: const TextStyle(color: mutedColor),
                ),
              ],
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
      backgroundColor: textColor,
      foregroundColor: canvasColor,
    ),
    icon: Icon(
      playback.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
      size: size * .51,
    ),
  );
}
