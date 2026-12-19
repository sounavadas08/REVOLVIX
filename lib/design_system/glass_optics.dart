import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

enum GlassQuality {
  performance('Performance'),
  balanced('Balanced'),
  ultra('Ultra');

  const GlassQuality(this.label);
  final String label;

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

  static Future<ui.FragmentProgram?> load() async {
    if (!ui.ImageFilter.isShaderFilterSupported) return null;
    try {
      return await ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag');
    } on Exception {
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
    required this.child,
  });
  final double radius;
  final double strength;
  final double blur;
  final Widget child;

  @override
  State<GlassBackdrop> createState() => _GlassBackdropState();
}

class _GlassBackdropState extends State<GlassBackdrop> {
  ui.FragmentShader? _shader;
  ui.FragmentProgram? _program;

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = GlassScope.of(context);
    final quality = scope?.quality ?? GlassQuality.balanced;
    final ultra = quality == GlassQuality.ultra;
    final lens = widget.strength > 0 && quality != GlassQuality.performance;
    final program = lens && ui.ImageFilter.isShaderFilterSupported
        ? scope?.program
        : null;
    if (_program != program) {
      _shader?.dispose();
      _program = program;
      _shader = program?.fragmentShader();
    }
    final sigma =
        widget.blur *
        (lens
            ? (ultra ? .21 : .30)
            : quality == GlassQuality.performance
            ? .36
            : .72);
    final frost = ui.ImageFilter.blur(
      sigmaX: sigma,
      sigmaY: sigma,
      tileMode: TileMode.clamp,
    );
    Widget content = widget.child;
    if (_shader case final shader?) {
      final scale = MediaQuery.devicePixelRatioOf(context);
      shader
        ..setFloat(2, widget.radius * scale)
        ..setFloat(3, (ultra ? 12 : 8) * scale * widget.strength)
        ..setFloat(4, ultra ? .115 : 0);
      // Separate passes keep the blur visible on Impeller's GLES backend.
      content = BackdropFilter(
        filter: ui.ImageFilter.shader(shader, filterQuality: FilterQuality.low),
        child: content,
      );
    }
    return BackdropFilter(filter: frost, child: content);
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
      paint
        ..strokeWidth = .8
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x2049dfff), Color(0x00ffffff), Color(0x21ffc1ef)],
        ).createShader(bounds);
      canvas.drawRRect(shape.deflate(1.9), paint);
    }
  }

  @override
  bool shouldRepaint(GlassRim oldDelegate) =>
      radius != oldDelegate.radius ||
      light != oldDelegate.light ||
      ultra != oldDelegate.ultra ||
      strength != oldDelegate.strength;
}
