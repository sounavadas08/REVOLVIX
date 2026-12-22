import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:revolvix/design_system/glass_optics.dart';
import 'package:revolvix/design_system/liquid_glass.dart'
    show LiquidGlassButton, LiquidGlassContainer;
import 'package:revolvix/design_system/music_components.dart';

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
      expect(
        find.byType(BackdropFilter),
        q == GlassQuality.performance ? findsNothing : findsOneWidget,
      );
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

  testWidgets('liquid glass NavBar supports tap, drag-to-scrub and reduced motion', (
    tester,
  ) async {
    const items = <NavDestination>[
      (label: 'Home', icon: Icons.home_outlined, activeIcon: Icons.home_rounded),
      (label: 'Search', icon: Icons.search_rounded, activeIcon: Icons.search_rounded),
      (label: 'Library', icon: Icons.library_music_outlined, activeIcon: Icons.library_music_rounded),
      (label: 'Profile', icon: Icons.person_outline_rounded, activeIcon: Icons.person_rounded),
    ];
    var selected = 0;

    Widget build({required bool effects, required bool reduced}) => MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: StatefulBuilder(
              builder: (_, setState) => GlassScope(
                quality: GlassQuality.ultra,
                enabled: effects,
                program: null,
                child: NavBar(
                  destinations: items,
                  selected: selected,
                  effects: effects,
                  reduced: reduced,
                  onSelected: (index) => setState(() => selected = index),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpWidget(build(effects: true, reduced: false));
    expect(
      find.byWidgetPredicate((w) => w is CustomPaint && w.painter is LensRim),
      findsOneWidget,
    );

    await tester.tap(find.bySemanticsLabel('Library'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(selected, 2);
    final activeRim = tester.widget<CustomPaint>(
      find.byWidgetPredicate((w) => w is CustomPaint && w.painter is LensRim),
    );
    expect((activeRim.painter! as LensRim).ripple, inOpenClosedRange(0.0, 1.0));
    await tester.pumpAndSettle();

    // Drag-to-scrub from Library slot to Home slot snaps and updates selected tab.
    final bar = find.byType(NavBar);
    final rect = tester.getRect(bar);
    final gesture = await tester.startGesture(
      Offset(rect.left + rect.width * 0.62, rect.center.dy),
    );
    await gesture.moveBy(Offset(-rect.width * 0.50, 0));
    await tester.pump(const Duration(milliseconds: 40));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(selected, 0);

    // Reduced motion and disabled effects remove lens rim cleanly and stay tappable.
    await tester.pumpWidget(build(effects: false, reduced: true));
    expect(
      find.byWidgetPredicate((w) => w is CustomPaint && w.painter is LensRim),
      findsNothing,
    );
    await tester.tap(find.bySemanticsLabel('Profile'));
    await tester.pumpAndSettle();
    expect(selected, 3);
    expect(tester.getSize(bar).height, 56);

    // Narrow dock width (beside MiniPlayer.inline) switches cleanly to icons only.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: 220,
              child: GlassScope(
                quality: GlassQuality.balanced,
                enabled: true,
                program: null,
                child: NavBar(
                  destinations: items,
                  selected: 0,
                  effects: true,
                  reduced: false,
                  onSelected: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(Text), findsNothing);
    expect(find.bySemanticsLabel('Library'), findsOneWidget);
  });

  testWidgets('non-frosted cards skip BackdropFilter and buttons keep rim', (
    tester,
  ) async {
    final rim = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.foregroundPainter is GlassRim,
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: GlassScope(
          quality: GlassQuality.ultra,
          enabled: true,
          program: null,
          child: Center(
            child: LiquidGlassContainer(
              frosted: false,
              strength: 1,
              child: Text('Card'),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsNothing);
    expect(rim, findsNothing);
    expect(find.text('Card'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: GlassScope(
          quality: GlassQuality.balanced,
          enabled: true,
          program: null,
          child: Center(
            child: LiquidGlassButton(
              onPressed: () {},
              icon: const Icon(Icons.lyrics_outlined),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(rim, findsOneWidget);
  });

  testWidgets('Performance UI mode removes glass blur and uses basic NavBar', (
    tester,
  ) async {
    const items = <NavDestination>[
      (label: 'Home', icon: Icons.home_outlined, activeIcon: Icons.home_rounded),
      (label: 'Search', icon: Icons.search_rounded, activeIcon: Icons.search_rounded),
    ];
    expect(
      GlassQuality.ultra.summary,
      'Liquid glass with best possible animation',
    );
    expect(
      GlassQuality.balanced.summary,
      'Frosted glass with a bit minimal animations',
    );
    expect(
      GlassQuality.performance.summary,
      'No glass effect with basic animation',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassScope(
            quality: GlassQuality.performance,
            enabled: true,
            program: null,
            child: Center(
              child: NavBar(
                destinations: items,
                selected: 0,
                effects: true,
                reduced: false,
                onSelected: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsNothing);
    expect(
      find.byWidgetPredicate((w) => w is CustomPaint && w.painter is LensRim),
      findsNothing,
    );
    expect(find.byType(AnimatedPositionedDirectional), findsOneWidget);
  });

  testWidgets('LiquidGlassToggle morphs on press in Ultra and skips blur in idle/Performance', (
    tester,
  ) async {
    var value = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) => GlassScope(
              quality: GlassQuality.ultra,
              enabled: true,
              program: null,
              child: Center(
                child: LiquidGlassToggle(
                  value: value,
                  label: 'Test switch',
                  onChanged: (next) => setState(() => value = next),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // Idle toggle uses zero BackdropFilter cost.
    expect(find.byType(BackdropFilter), findsNothing);
    // Pressing morphs the thumb into a glass capsule.
    final center = tester.getCenter(find.byType(LiquidGlassToggle));
    final gesture = await tester.startGesture(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.byType(BackdropFilter), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(value, isFalse);
    expect(find.byType(BackdropFilter), findsNothing);

    // Performance mode keeps zero BackdropFilter even while held.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassScope(
            quality: GlassQuality.performance,
            enabled: true,
            program: null,
            child: Center(
              child: LiquidGlassToggle(
                value: true,
                label: 'Perf switch',
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    final perfGesture = await tester.startGesture(
      tester.getCenter(find.byType(LiquidGlassToggle)),
    );
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.byType(BackdropFilter), findsNothing);
    await perfGesture.up();

    // Non-live-blur buttons render zero BackdropFilters while keeping GlassRim.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassScope(
            quality: GlassQuality.ultra,
            enabled: true,
            program: null,
            child: Center(
              child: LiquidGlassButton(
                liveBlur: false,
                onPressed: () {},
                icon: const Icon(Icons.play_arrow_rounded),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsNothing);
    expect(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.foregroundPainter is GlassRim,
      ),
      findsOneWidget,
    );
  });
}
