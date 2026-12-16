import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../features/library/local_library.dart';

const musicPreview = bool.fromEnvironment('REVOLVIX_UI_PREVIEW');

const previewPortraits = {
  'Mira Vale': 'assets/preview/mira-vale.jpg',
  'North Relay': 'assets/preview/north-relay.jpg',
  'June Avenue': 'assets/preview/june-avenue.jpg',
  'Coastline Echo': 'assets/preview/coastline-echo.jpg',
};

Future<void> populateMusicPreview(LocalLibrary library) async {
  if (library.setting('preview-seeded') == 'on') return;
  for (var index = 1; index <= 12; index++) {
    final asset = 'track_${index.toString().padLeft(2, '0')}.mp3';
    final bytes = await rootBundle.load('assets/preview/$asset');
    final file = File(p.join(library.root.path, asset));
    await file.writeAsBytes(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
    try {
      final result = await library.importFiles([XFile(file.path)]);
      if (result.failed != 0) {
        throw StateError('Could not import preview audio.');
      }
    } finally {
      await file.delete();
    }
  }
  const lyrics = '''
[00:03.00] A light above the avenue
[00:08.00] The skyline leans into the blue
[00:14.00] The windows flicker one by one
[00:20.00] We walk until the morning comes
[00:27.00] Every color finds its place
[00:32.00] Nothing here is standing still
''';
  final tracks = library.tracks();
  final playlist =
      library.playlists().firstOrNull ?? library.createPlaylist('Late Shift');
  for (final track in tracks) {
    library.saveLyrics(track.id, lyrics);
  }
  if (tracks.isNotEmpty) {
    library.setLiked(tracks.first.id, true);
    for (final track in tracks.take(6)) {
      library.savePosition(track.id, Duration.zero);
    }
  }
  for (final track in tracks.take(5)) {
    library.addTrackToPlaylist(playlist.id, track.id);
  }
  library.saveSetting(
    'search-history:guest',
    '["Amber Signal","Soft Circuit"]',
  );
  library.saveSetting('preview-seeded', 'on');
}
