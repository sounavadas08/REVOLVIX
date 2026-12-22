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
        ui.FragmentProgram? effect, {
        bool horizontalBands = false,
      }) async {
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
                        if (horizontalBands)
                          const Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: ColoredBox(color: Color(0xffe53935))),
                              Expanded(child: ColoredBox(color: Color(0xff1e88e5))),
                            ],
                          )
                        else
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
        // Verify vertical orientation is not flipped (red band stays on top, blue on bottom).
        final bands = await render(
          GlassQuality.ultra,
          program,
          horizontalBands: true,
        );
        final topIdx = 4 * (300 * 64 + 150);
        final botIdx = 4 * (300 * 96 + 150);
        expect(
          bands[topIdx],
          greaterThan(bands[topIdx + 2]),
          reason: 'Top half of capsule must sample red, not flipped blue.',
        );
        expect(
          bands[botIdx + 2],
          greaterThan(bands[botIdx]),
          reason: 'Bottom half of capsule must sample blue, not flipped red.',
        );
      }
    },
  );
}
