import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:revolvix/design_system/liquid_glass.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'native glass renders on a striped backdrop and changes its rim',
    (tester) async {
      final key = GlobalKey();
      final program = await GlassScope.load();
      if (ui.ImageFilter.isShaderFilterSupported) expect(program, isNotNull);
      Future<Uint8List> render(
        GlassQuality quality,
        ui.FragmentProgram? effect,
      ) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: revolvixTheme(Brightness.dark),
            home: Center(
              child: RepaintBoundary(
                key: key,
                child: SizedBox(
                  width: 300,
                  height: 160,
                  child: GlassScope(
                    enabled: true,
                    quality: quality,
                    program: effect,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < 12; i++)
                              Expanded(
                                child: ColoredBox(
                                  color: i.isEven ? Colors.black : Colors.white,
                                ),
                              ),
                          ],
                        ),
                        const Center(
                          child: LiquidGlassContainer(
                            radius: 28,
                            strength: 1,
                            child: SizedBox(width: 260, height: 56),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage();
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        image.dispose();
        return bytes!.buffer.asUint8List();
      }

      final fallback = await render(GlassQuality.ultra, null);
      final active = await render(GlassQuality.ultra, program);
      final performance = await render(GlassQuality.performance, null);
      int difference(Uint8List a, Uint8List b, int y) {
        var sum = 0;
        for (var x = 50; x < 250; x++) {
          final index = 4 * (300 * y + x);
          sum += (a[index] - b[index]).abs();
        }
        return sum;
      }

      expect(difference(active, performance, 80), greaterThan(1000));
      if (program != null) {
        expect(
          difference(active, fallback, 54),
          greaterThan(300),
          reason: 'The curved rim should bend the stripes.',
        );
      }
    },
  );
}
