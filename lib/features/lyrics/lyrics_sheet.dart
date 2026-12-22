import 'dart:async';
import 'dart:io';

import 'package:flutter_lyric/flutter_lyric.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../../design_system/liquid_glass.dart';
import '../../design_system/music_theme.dart';
import '../library/local_library.dart';
import '../playback/playback_controller.dart';
import 'lyrics_service.dart';

class LyricsView extends StatelessWidget {
  const LyricsView({
    super.key,
    required this.library,
    required this.playback,
    required this.effects,
    required this.reduced,
    this.preview = false,
    this.bottomDock,
  });

  final LocalLibrary library;
  final PlaybackController playback;
  final bool effects;
  final bool reduced;
  final bool preview;
  final Widget? bottomDock;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Stack(
      fit: StackFit.expand,
      children: [
        ListenableBuilder(
          listenable: playback,
          builder: (_, _) => AmbientArtworkBackground(
            artworkPath: playback.activeCoverPath,
            artworkUrl: playback.activeCoverUrl,
            effects:
                (Platform.isWindows || effects) &&
                library.setting('live-background') != 'off',
            reduceMotion: reduced,
            immersive: true,
          ),
        ),
        SafeArea(
          child: Column(
            children: [
              Expanded(
                child: LyricsPanel(
                  library: library,
                  playback: playback,
                  fullscreen: true,
                  effects: effects,
                  preview: preview,
                  reduced: reduced,
                ),
              ),
              ?bottomDock,
            ],
          ),
        ),
      ],
    ),
  );
}

/// Modal or embedded synchronized lyrics reader and editor.
class LyricsPanel extends StatefulWidget {
  const LyricsPanel({
    super.key,
    required this.library,
    required this.playback,
    this.embedded = false,
    this.fullscreen = false,
    this.effects = true,
    this.reduced = false,
    this.preview = false,
  });

  final LocalLibrary library;
  final PlaybackController playback;
  final bool embedded;
  final bool fullscreen;
  final bool effects;
  final bool reduced;
  final bool preview;

  @override
  State<LyricsPanel> createState() => _LyricsPanelState();
}

class _LyricsPanelState extends State<LyricsPanel> {
  StreamSubscription<Duration>? _position;
  int _request = 0;
  TrackLyrics? _lyrics;
  bool _loading = true;
  String? _loadedTrackId;
  String _source = 'Automatic';
  bool _translated = false;
  static const _sizes = {
    'Small': 0.84,
    'Medium': 1.0,
    'Large': 1.18,
    'Extra large': 1.36,
  };
  late String _size = widget.library.setting('lyrics-size') ?? 'Medium';
  double get _scale => widget.fullscreen ? _sizes[_size] ?? 1 : 1;

  static const _previewTranslation = [
    'सड़क के ऊपर एक रोशनी',
    'शहर की रेखा नीले रंग में झुकती है',
    'खिड़कियाँ एक-एक कर चमकती हैं',
    'हम सुबह तक चलते रहते हैं',
    'हर रंग को अपनी जगह मिलती है',
    'यहाँ कुछ भी थमा नहीं है',
  ];

  late final LyricController _lyricController;

  @override
  void initState() {
    super.initState();
    _lyricController = LyricController();
    _translated = widget.library.setting('preview-translation') == 'Hindi';
    if (widget.preview &&
        widget.library.setting('preview-lyrics-source') == 'Local') {
      _source = 'Local';
    }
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

  bool _canTranslate(TrackLyrics? lyrics) =>
      widget.preview &&
      lyrics?.lines.length == _previewTranslation.length &&
      lyrics?.lines.firstOrNull?.text == 'A light above the avenue';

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
      if (_source != 'LRCLIB') {
        loaded = await loadLyricsForTrack(
          library: widget.library,
          localTrack: playback.current,
          activeId: activeId,
        );
      }
      if (loaded == null &&
          (_source == 'LRCLIB' || _source == 'Automatic') &&
          !widget.preview &&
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
      final useTranslation = _translated && _canTranslate(loaded);
      final document = useTranslation
          ? TrackLyrics(
              lines: [
                for (var i = 0; i < loaded.lines.length; i++)
                  LyricsLine(
                    timestamp: loaded.lines[i].timestamp,
                    text: _previewTranslation[i],
                  ),
              ],
              isSynced: true,
              sourceLabel: loaded.sourceLabel,
            )
          : loaded;
      _lyricController.load(document.toRawText());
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
    if (!mounted) return;
    widget.library.saveLyrics(trackId, text);
    _source = 'Local';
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
      _source = 'Local';
      await _load();
    }
  }

  Widget _buildLyricWidget() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final lyrics = _lyrics;
    if (lyrics == null || lyrics.lines.isEmpty) {
      return Center(
        child: SingleChildScrollView(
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
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                line.text,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 20 * _scale,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      );
    }
    final reduced = widget.reduced || MediaQuery.disableAnimationsOf(context);
    return LyricView(
      controller: _lyricController,
      onLineTap: (line) => widget.playback.seek(line.seekPosition),
      preset: LyricPreset(
        activeAnchor: const LyricAnchor.fraction(.5),
        textAlign: TextAlign.center,
        // Measure at the largest size so a two-line lyric never scales beyond
        // the viewport while the next one takes focus.
        layoutMode: LyricLayoutMode.fixed,
        lineSpacing: 11,
        lineTransition: reduced
            ? const LyricLineTransition.none()
            : const LyricLineTransition.effects([LyricLineEffect.scale(.76)]),
        edgeFade: const LyricEdgeFade.fraction(top: .22, bottom: .22),
        distanceBlur:
            (Platform.isWindows || (widget.fullscreen && widget.effects)) &&
                !MediaQuery.highContrastOf(context) &&
                widget.library.setting('blur-lyrics') != 'off'
            ? const LyricDistanceBlur(
                maxSigma: 3.0,
                sigmaPerLine: .75,
                whenBrowsing: false,
              )
            : const LyricDistanceBlur(sigmaPerLine: 0),
        countdown: const LyricCountdown(
          dotDuration: Duration(milliseconds: 1500),
          breathDuration: Duration(seconds: 3),
        ),
        scrollAnimation: reduced
            ? const LyricScrollAnimation.none()
            : const LyricScrollAnimation.fixed(),
        textStyle: TextStyle(
          fontSize: widget.fullscreen ? 21 * _scale : 18,
          height: 1.35,
          fontWeight: FontWeight.w600,
          color: colors.onSurface.withValues(alpha: .53),
        ),
        activeTextStyle: TextStyle(
          fontSize:
              widget.fullscreen &&
                  widget.library.setting('preview-lyrics-style') != 'Classic'
              ? 30 * _scale
              : 23 * _scale,
          height: 1.35,
          fontWeight: FontWeight.w800,
          color: colors.onSurface,
        ),
      ),
    );
  }

  void _openSourcePicker() {
    showGlassSheet(
      context: context,
      effects: widget.effects,
      reduced: widget.reduced,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: const Text('Lyrics sources', style: MusicTheme.heading),
              subtitle: Text(_lyrics?.sourceLabel ?? 'Choose a source'),
            ),
            for (final source in [
              'Automatic',
              'Local',
              if (!widget.preview) 'LRCLIB',
            ])
              ListTile(
                title: Text(source),
                trailing: source == _source
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () {
                  Navigator.pop(sheet);
                  _source = source;
                  _load();
                },
              ),
            ListTile(
              leading: const Icon(Icons.translate_rounded),
              title: const Text('Translate lyrics'),
              onTap: () {
                Navigator.pop(sheet);
                _openTranslation();
              },
            ),
            ListTile(
              leading: const Icon(Icons.file_open_outlined),
              title: const Text('Load .lrc file'),
              onTap: () {
                Navigator.pop(sheet);
                _importLrcFile();
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_note_rounded),
              title: const Text('Edit lyrics'),
              onTap: () {
                Navigator.pop(sheet);
                _editLyricsDialog();
              },
            ),
          ],
        ),
      ),
    );
  }

  void _openTranslation() {
    showGlassSheet(
      context: context,
      effects: widget.effects,
      reduced: widget.reduced,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
              title: Text('Translate lyrics', style: MusicTheme.heading),
            ),
            if (_canTranslate(_lyrics))
              for (final language in ['Original', 'Hindi'])
                ListTile(
                  title: Text(language),
                  trailing: _translated == (language == 'Hindi')
                      ? const Icon(Icons.check_rounded)
                      : null,
                  onTap: () {
                    Navigator.pop(sheet);
                    _translated = language == 'Hindi';
                    widget.library.saveSetting('preview-translation', language);
                    _load();
                  },
                ),
            if (!_canTranslate(_lyrics))
              const ListTile(
                title: Text('No translation available for this track.'),
              ),
          ],
        ),
      ),
    );
  }

  void _chooseSize() => showGlassSheet(
    context: context,
    effects: widget.effects,
    reduced: widget.reduced,
    builder: (sheet) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const ListTile(
            title: Text('Lyrics text size', style: MusicTheme.heading),
          ),
          for (final size in _sizes.entries)
            ListTile(
              title: Text(
                size.key,
                style: TextStyle(fontSize: 18 * size.value),
              ),
              selected: size.key == _size,
              trailing: size.key == _size
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () {
                widget.library.saveSetting('lyrics-size', size.key);
                setState(() => _size = size.key);
                Navigator.pop(sheet);
              },
            ),
        ],
      ),
    ),
  );

  Widget _fullscreen(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(17, 12, 17, 8),
        child: Row(
          children: [
            LiquidGlassButton(
              tooltip: 'Close lyrics',
              effects: widget.effects,
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close_rounded),
            ),
            const SizedBox(width: 9),
            LiquidGlassButton(
              tooltip: 'Lyrics text size',
              effects: widget.effects,
              onPressed: _chooseSize,
              icon: const Text(
                'A',
                style: TextStyle(fontSize: 21, fontWeight: FontWeight.w600),
              ),
            ),
            const Spacer(),
            TrackArtwork(
              size: 48,
              radius: 11,
              path: widget.playback.activeCoverPath,
              url: widget.playback.activeCoverUrl,
            ),
          ],
        ),
      ),
      Expanded(child: _buildLyricWidget()),
      Padding(
        padding: const EdgeInsets.only(bottom: 16, top: 6),
        child: LiquidGlassContainer(
          effects: widget.effects,
          radius: 24,
          strength: .5,
          child: TextButton.icon(
            onPressed: _openSourcePicker,
            iconAlignment: IconAlignment.end,
            icon: const Icon(Icons.expand_less_rounded, size: 18),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.onSurface,
            ),
            label: const Text(
              'LRC LIB',
              style: TextStyle(letterSpacing: .9, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (widget.fullscreen) return _fullscreen(context);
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
