import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

enum GlassQuality {
  performance('Performance', 'No glass effect with basic animation'),
  balanced('Balanced', 'Frosted glass with a bit minimal animations'),
  ultra('Ultra', 'Liquid glass with best possible animation');

  const GlassQuality(this.label, this.summary);
  final String label;
  final String summary;

  static GlassQuality fromSetting(String? value) =>
      values.where((q) => q.name == value).firstOrNull ?? balanced;
}

// Above the Navigator so dialogs, sheets and the full player share preferences.
class GlassScope extends InheritedWidget {
  const GlassScope({
    super.key,
    required this.quality,
    required this.enabled,
    required this.program,
    required super.child,
  });

  final GlassQuality quality;
  final bool enabled;
  final ui.FragmentProgram? program;

  static GlassScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GlassScope>();

  static GlassQuality qualityOf(BuildContext context) =>
      of(context)?.quality ?? GlassQuality.balanced;

  static bool effectsOf(BuildContext context) {
    final scope = of(context);
    return (scope?.enabled ?? true) &&
        (scope?.quality ?? GlassQuality.balanced) != GlassQuality.performance &&
        !MediaQuery.highContrastOf(context);
  }

  static Future<ui.FragmentProgram?> load() async {
    if (!ui.ImageFilter.isShaderFilterSupported) return null;
    try {
      return await ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag');
    } on Object {
      return null;
    }
  }

  @override
  bool updateShouldNotify(GlassScope oldWidget) =>
      quality != oldWidget.quality ||
      enabled != oldWidget.enabled ||
      program != oldWidget.program;
}

/// Only the backdrop goes through the optical filter. Labels stay sharp.
class GlassBackdrop extends StatefulWidget {
  const GlassBackdrop({
    super.key,
    required this.radius,
    required this.strength,
    required this.blur,
    this.dispersion,
    required this.child,
  });
  final double radius;
  final double strength;
  final double blur;
  final double? dispersion;
  final Widget child;

  @override
  State<GlassBackdrop> createState() => _GlassBackdropState();
}

class _GlassBackdropState extends State<GlassBackdrop> {
  ui.FragmentShader? _shader;
  ui.FragmentProgram? _program;
  ui.ImageFilter? _frost;
  double? _lastSigma;
  double? _lastRadius;
  double? _lastDepth;
  double? _lastDispersion;

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = GlassScope.of(context);
    final quality = scope?.quality ?? GlassQuality.balanced;
    if (quality == GlassQuality.performance) return widget.child;
    final ultra = quality == GlassQuality.ultra;
    // Ultra uses liquid refraction shaders when supported; Balanced uses pure frosted blur.
    final lens = ultra && widget.strength > 0;
    final program = lens && ui.ImageFilter.isShaderFilterSupported
        ? scope?.program
        : null;
    if (_program != program) {
      _shader?.dispose();
      _program = program;
      try {
        _shader = program?.fragmentShader();
      } on Object {
        _shader = null;
      }
      _lastRadius = null;
      _lastDepth = null;
      _lastDispersion = null;
    }
    final sigma = widget.blur <= 0
        ? 0.0
        : (widget.blur * (lens ? .21 : .72)).clamp(0.0, 24.0);
    Widget content = widget.child;
    if (_shader case final shader?) {
      try {
        final scale = MediaQuery.devicePixelRatioOf(context);
        final radius = widget.radius * scale;
        final depth = 12 * scale * widget.strength;
        final dispersion = widget.dispersion ?? 0;
        if (radius != _lastRadius) {
          shader.setFloat(2, radius);
          _lastRadius = radius;
        }
        if (depth != _lastDepth) {
          shader.setFloat(3, depth);
          _lastDepth = depth;
        }
        if (dispersion != _lastDispersion) {
          shader.setFloat(4, dispersion);
          _lastDispersion = dispersion;
        }
        // Separate passes keep the blur visible on Impeller's GLES backend.
        content = BackdropFilter(
          filter: ui.ImageFilter.shader(
            shader,
            filterQuality: FilterQuality.low,
          ),
          child: content,
        );
      } on Object {
        _shader?.dispose();
        _shader = null;
      }
    }
    if (sigma <= 0.01) return content;
    if (_lastSigma != sigma || _frost == null) {
      _lastSigma = sigma;
      _frost = ui.ImageFilter.blur(
        sigmaX: sigma,
        sigmaY: sigma,
        tileMode: TileMode.clamp,
      );
    }
    // Coalesce sibling frosted pills inside a BackdropGroup into one GPU readback.
    if (_shader == null && BackdropGroup.of(context) != null) {
      return BackdropFilter.grouped(filter: _frost!, child: content);
    }
    return BackdropFilter(filter: _frost!, child: content);
  }
}

/// Opposing highlights keep the bevel visible on flat or very dark backgrounds.
class GlassRim extends CustomPainter {
  const GlassRim(this.radius, this.light, this.ultra, this.strength);
  final double radius;
  final bool light;
  final bool ultra;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.shortestSide < 6) return;
    final bounds = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(
      bounds,
      Radius.circular(radius),
    ).scaleRadii();
    final white = Colors.white;
    final peak = (light ? .82 : .57) * (ultra ? 1.13 : 1.0) * strength;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = ultra ? 1.2 : 1
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const [0, .22, .47, .76, 1],
        colors: [
          white.withValues(alpha: peak),
          white.withValues(alpha: peak * .32),
          white.withValues(alpha: .025),
          white.withValues(alpha: peak * .23),
          white.withValues(alpha: peak * .78),
        ],
      ).createShader(bounds);
    canvas.drawRRect(shape.deflate(paint.strokeWidth / 2), paint);
    if (ultra) {
      // Clean thin inner contour shadow/highlight mimicking convex 3D glass thickness.
      paint
        ..strokeWidth = .75
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: light ? .26 : .14),
            Colors.transparent,
            Colors.white.withValues(alpha: light ? .16 : .08),
          ],
        ).createShader(bounds);
      canvas.drawRRect(shape.deflate(1.7), paint);
    }
  }

  @override
  bool shouldRepaint(GlassRim oldDelegate) =>
      radius != oldDelegate.radius ||
      light != oldDelegate.light ||
      ultra != oldDelegate.ultra ||
      strength != oldDelegate.strength;
}

/// Soft frosted glass rim and specular dome highlight for the sliding NavBar capsule.
class LensRim extends CustomPainter {
  const LensRim({
    required this.radius,
    required this.light,
    required this.lift,
    this.ripple = 0,
  });

  final double radius;
  final bool light;
  final double lift;
  final double ripple;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.shortestSide < 8) return;
    final bounds = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(
      bounds,
      Radius.circular(radius),
    ).scaleRadii();

    // Subtle top dome highlight mimicking curved frosted glass.
    final dome = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0, .42, .82, 1],
        colors: [
          Colors.white.withValues(
            alpha: ((light ? .44 : .18) + .08 * lift).clamp(0.0, 1.0),
          ),
          Colors.white.withValues(alpha: light ? .12 : .03),
          Colors.transparent,
          Colors.white.withValues(alpha: (.05 + .05 * lift).clamp(0.0, 1.0)),
        ],
      ).createShader(bounds);
    canvas.drawRRect(shape, dome);

    // Expanding bouncy ripple bloom when a tab is tapped or settles.
    if (ripple > 0.001 && ripple < 0.999) {
      final fade = (1.0 - ripple) * (1.0 - ripple);
      final bloom = Paint()
        ..shader = RadialGradient(
          radius: 0.28 + 0.92 * ripple,
          colors: [
            Colors.white.withValues(alpha: ((light ? .38 : .22) * fade).clamp(0.0, 1.0)),
            Colors.white.withValues(alpha: ((light ? .16 : .10) * fade).clamp(0.0, 1.0)),
            Colors.transparent,
          ],
          stops: const [0, .58, 1],
        ).createShader(bounds);
      canvas.drawRRect(shape, bloom);

      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6 * (1.0 - 0.55 * ripple)
        ..color = Colors.white.withValues(
          alpha: ((light ? .55 : .34) * fade).clamp(0.0, 1.0),
        );
      canvas.drawRRect(shape.deflate(0.8 + 1.8 * (1.0 - ripple)), ring);
    }

    // Whisper-thin neutral specular hairline rim (no distracting rainbow wire).
    final bevel = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0, .35, .7, 1],
        colors: [
          Colors.white.withValues(
            alpha: ((light ? .72 : .34) + .12 * lift).clamp(0.0, 1.0),
          ),
          Colors.white.withValues(alpha: light ? .26 : .11),
          Colors.white.withValues(alpha: light ? .16 : .07),
          Colors.white.withValues(
            alpha: ((light ? .50 : .22) + .10 * lift).clamp(0.0, 1.0),
          ),
        ],
      ).createShader(bounds);
    canvas.drawRRect(shape.deflate(.45), bevel);
  }

  @override
  bool shouldRepaint(LensRim oldDelegate) =>
      radius != oldDelegate.radius ||
      light != oldDelegate.light ||
      lift != oldDelegate.lift ||
      ripple != oldDelegate.ripple;
}
