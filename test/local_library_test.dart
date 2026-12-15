import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:revolvix/features/library/local_library.dart';

Uint8List testWave({int seconds = 2, int frequency = 440}) {
  const rate = 8000;
  final samples = seconds * rate;
  final wave = ByteData(44 + samples * 2);
  void tag(int offset, String value) {
    for (var i = 0; i < value.length; i++) {
      wave.setUint8(offset + i, value.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  wave.setUint32(4, wave.lengthInBytes - 8, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  wave.setUint32(16, 16, Endian.little);
  wave.setUint16(20, 1, Endian.little);
  wave.setUint16(22, 1, Endian.little);
  wave.setUint32(24, rate, Endian.little);
  wave.setUint32(28, rate * 2, Endian.little);
  wave.setUint16(32, 2, Endian.little);
  wave.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  wave.setUint32(40, samples * 2, Endian.little);
  for (var i = 0; i < samples; i++) {
    final amplitude = (i * frequency ~/ (rate ~/ 2)).isEven ? 1200 : -1200;
    wave.setInt16(44 + i * 2, amplitude, Endian.little);
  }
  return wave.buffer.asUint8List();
}

void main() {
  test(
    'imports real media, deduplicates bytes and preserves resume and likes',
    () async {
      final directory = await Directory.systemTemp.createTemp('revolvix-unit-');
      addTearDown(() => directory.delete(recursive: true));
      final source = File('${directory.path}/First Recording.wav');
      await source.writeAsBytes(testWave());
      final duplicate = File('${directory.path}/A different filename.wav');
      await duplicate.writeAsBytes(testWave());
      final libraryRoot = Directory('${directory.path}/managed');
      var library = await LocalLibrary.open(libraryRoot);
      addTearDown(() => library.close());

      final batch = await library.importFiles([
        XFile(source.path),
        XFile(duplicate.path),
        XFile.fromData(Uint8List(3), name: 'ignored.exe'),
      ]);
      expect(batch, (added: 1, duplicates: 1, failed: 1));
      final track = library.tracks(query: 'recording first').single;
      await source.delete();
      expect(await File(track.path).readAsBytes(), testWave());

      library.setLiked(track.id, true);
      library.savePosition(track.id, const Duration(milliseconds: 1200));
      library.saveSetting('effects', 'off');
      library.close();
      library = await LocalLibrary.open(libraryRoot);
      expect(library.tracks(likedOnly: true).single.id, track.id);
      expect(
        library.resumePoint()?.position,
        const Duration(milliseconds: 1200),
      );
      expect(library.recentlyPlayed().single.id, track.id);
      expect(library.setting('effects'), 'off');

      await File(track.path).delete();
      final retry = await library.importFiles([XFile(duplicate.path)]);
      expect(retry.added, 1);
      expect(await File(track.path).exists(), isTrue);
      expect(library.tracks().single.liked, isTrue);

      final playlist = library.createPlaylist('Late Night');
      library.addTrackToPlaylist(playlist.id, track.id);
      expect(library.playlists().single.name, 'Late Night');
      expect(library.playlists().single.trackCount, 1);
      expect(library.playlistTracks(playlist.id).single.id, track.id);

      library.renamePlaylist(playlist.id, 'Night Drive');
      expect(library.playlists().single.name, 'Night Drive');

      library.saveLyrics(track.id, '[00:00.50] Studio tone');
      expect(library.readSavedLyrics(track.id), '[00:00.50] Studio tone');

      library.removeTrackFromPlaylist(playlist.id, track.id);
      expect(library.playlistTracks(playlist.id), isEmpty);
      library.deletePlaylist(playlist.id);
      expect(library.playlists(), isEmpty);
    },
  );
}
