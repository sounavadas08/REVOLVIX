import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';
import 'package:revolvix/design_system/music_motion.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'transport renders the play tip and pause gap with the requested tint',
    (tester) async {
      final key = GlobalKey();
      await AssetLottie('assets/motion/transport.json').load();
      Future<Uint8List> render(bool playing) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: RepaintBoundary(
                key: key,
                child: ColoredBox(
                  color: Colors.white,
                  child: TransportGlyph(
                    playing: playing,
                    size: 100,
                    color: Colors.black,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(Lottie), findsOneWidget);
        final image =
            await (key.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage();
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        image.dispose();
        return bytes!.buffer.asUint8List();
      }

      final play = await render(false);
      final pause = await render(true);
      int red(Uint8List image, int x, int y) => image[4 * (100 * y + x)];
      expect(red(play, 50, 50), lessThan(20));
      expect(red(play, 70, 29), greaterThan(230));
      expect(red(pause, 50, 50), greaterThan(230));
      expect(red(pause, 70, 29), lessThan(20));
    },
  );
}
