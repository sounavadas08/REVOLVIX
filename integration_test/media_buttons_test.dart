import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:revolvix/features/library/local_library.dart';
import 'package:revolvix/features/playback/playback_controller.dart';

import '../test/local_library_test.dart' show testWave;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Android headset and media session controls',
    (tester) async {
      await JustAudioBackground.init(
        androidNotificationChannelId: 'com.revolvix.music.playback',
        androidNotificationChannelName: 'Music playback',
        androidNotificationOngoing: true,
      );
      final root = await Directory.systemTemp.createTemp('revolvix-keys');
      addTearDown(() => root.delete(recursive: true));
      final library = await LocalLibrary.open(root);
      addTearDown(library.close);
      final file = await File('${root.path}/Buttons.wav')
          .writeAsBytes(testWave(seconds: 60));
      await library.importFiles([XFile(file.path)]);
      final playback = PlaybackController(library);
      addTearDown(playback.dispose);
      await playback.playTracks(library.tracks(), 0);
      expect(playback.error, isNull);
      await playback.player.positionStream
          .firstWhere((p) => p.inMilliseconds > 300)
          .timeout(const Duration(seconds: 10));
      for (final (command, expected) in [
        ('headset', false),
        ('headset', true),
        ('media', false),
        ('media', true),
        ('background', false),
        ('resume', true),
        ('toggle', false),
        ('toggle', true),
      ]) {
        expect(playback.playing, !expected);
        debugPrint('SEND_BUTTON $command');
        await playback.player.playingStream
            .firstWhere((playing) => playing == expected)
            .timeout(const Duration(seconds: 12));
        await Future<void>.delayed(const Duration(milliseconds: 450));
        expect(playback.playing, expected);
      }
      final position = playback.player.position;
      await playback.player.positionStream
          .firstWhere((p) => p > position + const Duration(milliseconds: 200))
          .timeout(const Duration(seconds: 5));
      await playback.player.stop();
    },
    skip:
        !Platform.isAndroid ||
        !const bool.fromEnvironment('REVOLVIX_BUTTON_TEST'),
  );
}
