import 'dart:async';
import 'dart:io';

import 'package:flutter_lyric/flutter_lyric.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../../design_system/liquid_glass.dart';
import '../library/local_library.dart';
import '../playback/playback_controller.dart';
import 'lyrics_service.dart';

/// Modal or embedded synchronized lyrics reader and editor.
class LyricsPanel extends StatefulWidget {
  const LyricsPanel({
    super.key,
    required this.library,
    required this.playback,
    this.embedded = false,
  });

  final LocalLibrary library;
  final PlaybackController playback;
  final bool embedded;

  @override
  State<LyricsPanel> createState() => _LyricsPanelState();
}

class _LyricsPanelState extends State<LyricsPanel> {
  StreamSubscription<Duration>? _position;
  int _request = 0;
  TrackLyrics? _lyrics;
  bool _loading = true;
  String? _loadedTrackId;

  late final LyricController _lyricController;

  @override
  void initState() {
    super.initState();
    _lyricController = LyricController();
    widget.playback.addListener(_onTrackChanged);
    _load();
  }

  @override
  void dispose() {
    _position?.cancel();
    _lyricController.dispose();
    widget.playback.removeListener(_onTrackChanged);

    super.dispose();
  }

  @override
  void didUpdateWidget(covariant LyricsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playback != widget.playback) {
      oldWidget.playback.removeListener(_onTrackChanged);
      widget.playback.addListener(_onTrackChanged);
      _load();
    }
  }

  void _onTrackChanged() {
    if (widget.playback.activeId != _loadedTrackId) {
      _load();
    }
  }

  Future<void> _load() async {
    final playback = widget.playback;
    final activeId = playback.activeId;
    final request = ++_request;
    _loadedTrackId = activeId;
    _position?.cancel();
    _lyricController.clear();
    setState(() {
      _loading = true;
      _lyrics = null;
    });
    TrackLyrics? loaded;
    try {
      loaded = await loadLyricsForTrack(
        library: widget.library,
        localTrack: playback.current,
        activeId: activeId,
      );
      if (loaded == null &&
          playback.remoteCurrent != null &&
          mounted &&
          request == _request) {
        loaded = await lookupTimedLyrics(
          playback.activeTitle ?? '',
          playback.activeArtist ?? '',
          playback.duration,
        );
      }
    } on Exception {
      // Import and paste are available even when the lookup is offline.
    }
    if (!mounted || request != _request || activeId != playback.activeId) {
      return;
    }
    if (loaded != null && loaded.isSynced) {
      _lyricController.load(loaded.toRawText());
      _lyricController.setPosition(playback.player.position);
      _position = playback.player.positionStream.listen(
        _lyricController.setPosition,
      );
    }
    setState(() {
      _lyrics = loaded;
      _loading = false;
    });
  }

  Future<void> _importLrcFile() async {
    final trackId = widget.playback.activeId;
    if (trackId == null) return;
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Lyrics files', extensions: ['lrc', 'txt']),
      ],
    );
    if (file == null || !mounted) return;
    final text = await File(file.path).readAsString();
    widget.library.saveLyrics(trackId, text);
    await _load();
  }

  Future<void> _editLyricsDialog() async {
    final trackId = widget.playback.activeId;
    if (trackId == null) return;
    final controller = TextEditingController(
      text:
          widget.library.readSavedLyrics(trackId) ?? _lyrics?.toRawText() ?? '',
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Lyrics (LRC or plain text)'),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: controller,
            maxLines: 12,
            decoration: const InputDecoration(
              hintText: '[00:12.00] Paste timed LRC or plain lyrics...',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    final raw = controller.text;
    controller.dispose();
    if (saved == true && mounted) {
      widget.library.saveLyrics(trackId, raw);
      await _load();
    }
  }

  Widget _buildLyricWidget() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final lyrics = _lyrics;
    if (lyrics == null || lyrics.lines.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.lyrics_outlined,
                size: 40,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              const Text(
                'No lyrics found for this track.',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
              ),
              const SizedBox(height: 6),
              Text(
                'Add a local .lrc file or paste timed lyrics to follow along.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _importLrcFile,
                    icon: const Icon(Icons.file_open_outlined),
                    label: const Text('Load .lrc'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _editLyricsDialog,
                    icon: const Icon(Icons.edit_note_rounded),
                    label: const Text('Paste lyrics'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final colors = Theme.of(context).colorScheme;
    if (!lyrics.isSynced) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          for (final line in lyrics.lines)
            Text(line.text, style: const TextStyle(fontSize: 19, height: 1.65)),
        ],
      );
    }
    return LyricView(
      controller: _lyricController,
      onLineTap: (line) => widget.playback.seek(line.seekPosition),
      preset: LyricPreset(
        textStyle: TextStyle(
          fontSize: 18,
          height: 1.35,
          fontWeight: FontWeight.w600,
          color: colors.onSurface.withValues(alpha: .64),
        ),
        activeTextStyle: TextStyle(
          fontSize: 23,
          height: 1.35,
          fontWeight: FontWeight.w800,
          color: colors.primary,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final playback = widget.playback;
    final title = playback.activeTitle ?? 'Lyrics';
    final artist = playback.activeSubtitle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            widget.embedded ? 14 : 20,
            widget.embedded ? 10 : 16,
            12,
            8,
          ),
          child: Row(
            children: [
              TrackArtwork(
                size: 40,
                path: playback.activeCoverPath,
                url: playback.activeCoverUrl,
                radius: 10,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    if (artist.isNotEmpty)
                      Text(
                        artist,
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
              IconButton(
                tooltip: 'Load .lrc file',
                onPressed: playback.hasTrack ? _importLrcFile : null,
                icon: const Icon(Icons.file_open_outlined, size: 20),
              ),
              IconButton(
                tooltip: 'Edit lyrics',
                onPressed: playback.hasTrack ? _editLyricsDialog : null,
                icon: const Icon(Icons.edit_note_rounded, size: 22),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: Color(0x22ffffff)),
        Expanded(child: _buildLyricWidget()),
      ],
    );
  }
}
