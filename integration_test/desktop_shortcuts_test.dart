import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:revolvix/app/library_shell.dart';
import 'package:revolvix/design_system/liquid_glass.dart';
import 'package:revolvix/features/library/local_library.dart';
import 'package:revolvix/features/playback/playback_controller.dart';

import '../test/local_library_test.dart' show testWave;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Space controls playback and Ctrl+K focuses search on Windows', (
    tester,
  ) async {
    final root = await Directory.systemTemp.createTemp('revolvix-shortcuts');
    addTearDown(() => root.delete(recursive: true));
    final library = await LocalLibrary.open(root);
    addTearDown(library.close);
    final file = await File('${root.path}/Shortcuts.wav')
        .writeAsBytes(testWave(seconds: 45));
    await library.importFiles([XFile(file.path)]);
    final playback = PlaybackController(library);
    addTearDown(playback.dispose);
    await playback.player.setVolume(0);
    await playback.playTracks(library.tracks(), 0, autoplay: false);
    expect(playback.error, isNull);
    await tester.pumpWidget(
      MaterialApp(
        theme: revolvixTheme(Brightness.dark),
        home: LibraryShell(library: library, playback: playback, preview: true),
      ),
    );
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
      await tester.pump();
    }

    Future<void> search() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
        isTrue,
      );
    }

    await settle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await settle();
    expect(playback.playing, isTrue);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await settle();
    expect(playback.playing, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await settle();
    expect(playback.playing, isFalse);
    await search();
    final field = tester.widget<TextField>(find.byType(TextField));
    field.controller!.text = 'Two words';
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await settle();
    expect(playback.playing, isFalse);
    await search();
    expect(
      field.controller!.selection.textInside(field.controller!.text),
      'Two words',
    );
    field.focusNode!.unfocus();
    await settle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await settle();
    expect(playback.playing, isTrue);
    await tester.tap(find.byTooltip('Open Now Playing').first);
    await settle();
    expect(find.text('Now Playing'), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await settle();
    expect(playback.playing, isFalse);
    await search();
    expect(find.byTooltip('Minimize Now Playing'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await playback.player.stop();
  }, skip: !Platform.isWindows);
}
