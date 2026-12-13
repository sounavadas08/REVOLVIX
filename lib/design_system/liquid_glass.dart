import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

const canvasColor = Color(0xff090d16);
const textColor = Color(0xfff1f4fc);
const mutedColor = Color(0xffa5adc2);
const accentColor = Color(0xffaa9cfb);
const cyanColor = Color(0xff80d8dd);

class LiquidGlassContainer extends StatelessWidget {
  const LiquidGlassContainer({
    super.key,
    required this.child,
    this.radius = 24,
    this.padding = EdgeInsets.zero,
    this.effects = true,
    this.tint = accentColor,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final bool effects;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final corners = BorderRadius.circular(radius);
    final surface = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: corners,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: effects
              ? [
                  Color.alphaBlend(
                    tint.withValues(alpha: .14),
                    const Color(0x45151d32),
                  ),
                  const Color(0x68101725),
                  const Color(0xb3101520),
                ]
              : [const Color(0xff1b2335), const Color(0xff111724)],
        ),
        border: Border.all(color: const Color(0x35c4cfff)),
      ),
      child: Padding(padding: padding, child: child),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: corners,
        boxShadow: const [
          BoxShadow(
            color: Color(0x4c03050b),
            blurRadius: 26,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: corners,
        child: effects
            ? BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                child: surface,
              )
            : surface,
      ),
    );
  }
}

class AmbientArtworkBackground extends StatefulWidget {
  const AmbientArtworkBackground({
    super.key,
    this.program,
    this.artworkPath,
    required this.effects,
    required this.reduceMotion,
  });

  final ui.FragmentProgram? program;
  final String? artworkPath;
  final bool effects;
  final bool reduceMotion;

  @override
  State<AmbientArtworkBackground> createState() =>
      _AmbientArtworkBackgroundState();
}

class _AmbientArtworkBackgroundState extends State<AmbientArtworkBackground>
    with SingleTickerProviderStateMixin {
  ui.FragmentShader? _shader;
  Color _tint = accentColor;
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 38),
  );

  @override
  void initState() {
    super.initState();
    _shader = widget.program?.fragmentShader();
    _updateMotion();
    _readArtwork();
  }

  @override
  void didUpdateWidget(covariant AmbientArtworkBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.program != widget.program) {
      _shader?.dispose();
      _shader = widget.program?.fragmentShader();
    }
    _updateMotion();
    if (oldWidget.artworkPath != widget.artworkPath) _readArtwork();
  }

  void _updateMotion() {
    final animate = widget.effects && !widget.reduceMotion && _shader != null;
    if (animate && !_motion.isAnimating) _motion.repeat();
    if (!animate && _motion.isAnimating) _motion.stop();
  }

  Future<void> _readArtwork() async {
    final path = widget.artworkPath;
    final tint = path == null ? accentColor : await _sampleCover(path);
    if (mounted && path == widget.artworkPath && _tint != tint) {
      setState(() => _tint = tint);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shader = widget.effects ? _shader : null;
    if (shader != null) {
      return RepaintBoundary(
        child: CustomPaint(painter: _AmbientPainter(shader, _tint, _motion)),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(-.45, -.7),
          radius: 1.15,
          colors: [
            Color.alphaBlend(_tint.withValues(alpha: .14), canvasColor),
            canvasColor,
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _motion.dispose();
    _shader?.dispose();
    super.dispose();
  }
}

Future<Color> _sampleCover(String path) async {
  try {
    final bytes = await File(path).readAsBytes();
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 24,
      targetHeight: 24,
    );
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        final rgba = await image.toByteData();
        if (rgba == null) return accentColor;
        double red = 0, green = 0, blue = 0, total = 0;
        for (var i = 0; i < rgba.lengthInBytes; i += 4) {
          final r = rgba.getUint8(i);
          final g = rgba.getUint8(i + 1);
          final b = rgba.getUint8(i + 2);
          final chroma =
              math.max(r, math.max(g, b)) - math.min(r, math.min(g, b));
          final weight = (chroma / 255) * rgba.getUint8(i + 3);
          red += r * weight;
          green += g * weight;
          blue += b * weight;
          total += weight;
        }
        if (total < 1) return accentColor;
        return Color.fromARGB(
          255,
          (red / total).round(),
          (green / total).round(),
          (blue / total).round(),
        );
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  } on Exception {
    return accentColor;
  }
}

class _AmbientPainter extends CustomPainter {
  _AmbientPainter(this.shader, this.tint, this.motion) : super(repaint: motion);

  final ui.FragmentShader shader;
  final Color tint;
  final Animation<double> motion;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, tint.r)
      ..setFloat(3, tint.g)
      ..setFloat(4, tint.b)
      ..setFloat(5, motion.value * math.pi * 2);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _AmbientPainter oldDelegate) =>
      oldDelegate.tint != tint ||
      oldDelegate.shader != shader ||
      oldDelegate.motion != motion;
}

class RevolvixMark extends StatelessWidget {
  const RevolvixMark({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: const _MarkPainter());
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.shortestSide;
    canvas.save();
    canvas.scale(width / 100);
    const colors = [accentColor, Color(0xffc2b8ff), cyanColor];
    for (var i = 0; i < colors.length; i++) {
      final radius = 42.0 - i * 11;
      final start = (-.29 + i * .69) * math.pi;
      final sweep = (1.46 - i * .08) * math.pi;
      const center = Offset(50, 50);
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start,
        sweep,
        false,
        Paint()
          ..color = colors[i]
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.8
          ..strokeCap = StrokeCap.round,
      );
      final dotAngle = start + sweep + .42;
      canvas.drawCircle(
        center + Offset(math.cos(dotAngle), math.sin(dotAngle)) * radius,
        2.8,
        Paint()..color = colors[i],
      );
    }
    canvas.drawCircle(const Offset(50, 50), 4, Paint()..color = textColor);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MarkPainter oldDelegate) => false;
}

class TrackArtwork extends StatelessWidget {
  const TrackArtwork({
    super.key,
    required this.size,
    this.path,
    this.url,
    this.radius = 14,
  });

  final double size;
  final String? path;
  final String? url;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final fallback = DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff292448), Color(0xff132235)],
        ),
      ),
      child: Center(child: RevolvixMark(size: size * .55)),
    );
    final cacheWidth = (size * MediaQuery.devicePixelRatioOf(context)).ceil();
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: path != null
            ? Image.file(
                File(path!),
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                cacheWidth: cacheWidth,
                errorBuilder: (_, _, _) => fallback,
              )
            : url != null
            ? Image.network(
                url!,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                cacheWidth: cacheWidth,
                errorBuilder: (_, _, _) => fallback,
              )
            : fallback,
      ),
    );
  }
}
