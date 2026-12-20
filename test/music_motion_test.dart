import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';
import 'package:revolvix/design_system/glass_optics.dart';
import 'package:revolvix/design_system/music_components.dart';
import 'package:revolvix/design_system/music_motion.dart';

void main() {
  testWidgets('transport reverses on rapid taps and respects Reduce Motion', (
    tester,
  ) async {
    await tester.runAsync(
      () => AssetLottie('assets/motion/transport.json').load(),
    );
    Widget player(bool playing, {bool reduced = false}) => MaterialApp(
      home: GlassScope(
        quality: GlassQuality.ultra,
        enabled: true,
        program: null,
        child: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: Center(
            child: TransportGlyph(
              playing: playing,
              size: 40,
              color: Colors.black,
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(player(false));
    await tester.pumpAndSettle();
    final glyph = find.byType(Lottie);
    Animation<double> progress() => tester.widget<Lottie>(glyph).controller!;
    expect(progress().value, 0);
    await tester.pumpWidget(player(true));
    await tester.pump(const Duration(milliseconds: 150));
    expect(progress().value, closeTo(.5, .01));
    await tester.pumpWidget(player(false));
    await tester.pump(const Duration(milliseconds: 60));
    expect(progress().value, lessThan(.5));
    await tester.pumpAndSettle();
    expect(progress().value, 0);
    await tester.pumpWidget(player(true, reduced: true));
    expect(glyph, findsNothing);
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
  });

  testWidgets(
    'like sparkles play once and never replay when rebuilding a saved like',
    (tester) async {
      await tester.runAsync(
        () => AssetLottie('assets/motion/sparks.json').load(),
      );
      Widget heart(bool liked) => MaterialApp(
        home: GlassScope(
          quality: GlassQuality.ultra,
          enabled: true,
          program: null,
          child: Center(child: FavoriteGlyph(liked: liked)),
        ),
      );
      await tester.pumpWidget(heart(false));
      await tester.pumpWidget(heart(true));
      await tester.pump(const Duration(milliseconds: 90));
      await tester.pump();
      expect(find.byType(Lottie), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.pumpWidget(heart(true));
      expect(find.byType(Lottie), findsNothing);
      expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
    },
  );

  testWidgets('loading waveform stops immediately when motion is disabled', (
    tester,
  ) async {
    await tester.runAsync(() => AssetLottie('assets/motion/wave.json').load());
    Widget wave(bool reduced) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: const Center(child: MusicWave()),
      ),
    );
    await tester.pumpWidget(wave(false));
    await tester.pump();
    expect(find.byType(Lottie), findsOneWidget);
    await tester.pumpWidget(wave(true));
    await tester.pumpAndSettle();
    expect(find.byType(Lottie), findsNothing);
    expect(find.byIcon(Icons.graphic_eq_rounded), findsOneWidget);
  });

  testWidgets(
    'artwork follows horizontal input and settles after cancel or release',
    (tester) async {
      var releases = 0;
      const cover = SizedBox.square(key: ValueKey('cover'), dimension: 220);
      final target = find.byKey(cover.key!);
      Widget player(bool reduced) => MaterialApp(
        home: Center(
          child: ArtworkDrag(
            reduced: reduced,
            onHorizontalDragEnd: (details) {
              if ((details.primaryVelocity ?? 0) > 300) releases++;
            },
            child: cover,
          ),
        ),
      );
      for (final reduced in [false, true]) {
        await tester.pumpWidget(player(reduced));
        final origin = tester.getCenter(target);
        final drag = await tester.startGesture(origin);
        await drag.moveBy(const Offset(-32, 0));
        await drag.moveBy(const Offset(-64, 0));
        await tester.pump();
        expect(
          tester.getCenter(target).dx,
          reduced ? equals(origin.dx) : lessThan(origin.dx),
        );
        await drag.cancel();
        await tester.pumpAndSettle();
        expect(tester.getCenter(target), origin);
        await tester.flingFrom(origin, const Offset(80, 0), 600);
        await tester.pumpAndSettle();
        expect(tester.getCenter(target), origin);
      }
      expect(releases, 2);
    },
  );
}
