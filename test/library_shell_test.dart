import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:revolvix/app/library_shell.dart';
import 'package:revolvix/features/library/local_library.dart';
import 'package:revolvix/features/playback/playback_controller.dart';

import 'local_library_test.dart' show testWave;

void main() {
  testWidgets('mobile navigation finds and likes imported audio', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(380, 800);
    addTearDown(tester.view.reset);
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('revolvix-widget-'),
    ))!;
    addTearDown(() => root.delete(recursive: true));
    final library = (await tester.runAsync(() => LocalLibrary.open(root)))!;
    addTearDown(library.close);
    await tester.runAsync(() async {
      final source = File('${root.path}/Studio take.wav');
      await source.writeAsBytes(testWave());
      await library.importFiles([XFile(source.path)]);
    });
    final playback = PlaybackController(library);
    addTearDown(playback.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: LibraryShell(library: library, playback: playback),
      ),
    );
    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'studio');
    await tester.pumpAndSettle();
    expect(find.text('Studio take'), findsOneWidget);
    await tester.tap(find.byTooltip('Like song'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.favorite_border_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Studio take'), findsOneWidget);
    expect(find.byTooltip('Remove from liked songs'), findsOneWidget);
  });
}
