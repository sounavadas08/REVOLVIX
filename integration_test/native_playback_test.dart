import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:revolvix/features/library/local_library.dart';
import 'package:revolvix/features/playback/playback_controller.dart';

import '../test/local_library_test.dart' show testWave;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'native media engine loads, seeks, plays and pauses two offline WAV files',
    (tester) async {
      final root = await Directory.systemTemp.createTemp('revolvix-native-');
      addTearDown(() => root.delete(recursive: true));
      final library = await LocalLibrary.open(root);
      addTearDown(library.close);
      final one = await File('${root.path}/One.wav')
          .writeAsBytes(testWave(seconds: 5));
      final two = await File('${root.path}/Two.wav')
          .writeAsBytes(testWave(seconds: 5, frequency: 220));
      expect(
        (await library.importFiles([XFile(one.path), XFile(two.path)])).added,
        2,
      );
      final playback = PlaybackController(library);
      addTearDown(playback.dispose);

      await playback.playTracks(library.tracks(), 0);
      expect(playback.error, isNull);
      expect(playback.duration?.inSeconds, 5);
      await playback.player.positionStream
          .firstWhere((value) => value > const Duration(milliseconds: 250))
          .timeout(const Duration(seconds: 10));
      await playback.seek(const Duration(seconds: 2));
      expect(
        playback.player.position.inMilliseconds,
        greaterThanOrEqualTo(1950),
      );
      await playback.toggle();
      expect(playback.playing, isFalse);
      await playback.select(1);
      await playback.player.currentIndexStream
          .firstWhere((index) => index == 1)
          .timeout(const Duration(seconds: 5));
      expect(playback.index, 1);
      expect(playback.playing, isTrue);
      await playback.player.stop();
    },
  );
}
