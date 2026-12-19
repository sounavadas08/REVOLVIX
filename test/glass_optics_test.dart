import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:revolvix/design_system/glass_optics.dart';
import 'package:revolvix/design_system/liquid_glass.dart'
    show LiquidGlassContainer;

void main() {
  test('glass quality defaults safely for older installations', () {
    expect(GlassQuality.fromSetting(null), GlassQuality.balanced);
    expect(GlassQuality.fromSetting('unknown'), GlassQuality.balanced);
    for (final q in GlassQuality.values) {
      expect(GlassQuality.fromSetting(q.name), q);
    }
  });
  testWidgets('glass fallback preserves content and respects accessibility', (
    tester,
  ) async {
    Widget build(
      GlassQuality mode, {
      bool enabled = true,
      bool contrast = false,
    }) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(highContrast: contrast),
        child: GlassScope(
          quality: mode,
          enabled: enabled,
          program: null,
          child: const Center(
            child: LiquidGlassContainer(
              strength: 1,
              child: SizedBox(width: 280, height: 52, child: Text('Music')),
            ),
          ),
        ),
      ),
    );
    final rim = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.foregroundPainter is GlassRim,
    );
    for (final q in GlassQuality.values) {
      await tester.pumpWidget(build(q));
      expect(find.byType(BackdropFilter), findsOneWidget);
      expect(
        rim,
        q == GlassQuality.performance ? findsNothing : findsOneWidget,
      );
      expect(
        tester.getSize(find.byType(LiquidGlassContainer)),
        const Size(280, 52),
      );
    }
    for (final view in [
      build(GlassQuality.ultra, enabled: false),
      build(GlassQuality.ultra, contrast: true),
    ]) {
      await tester.pumpWidget(view);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(rim, findsNothing);
      expect(find.text('Music'), findsOneWidget);
    }
  });
}
