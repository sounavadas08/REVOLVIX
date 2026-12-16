import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'music_theme.dart';

/// The Android 12 launch drawable is a high-density rendering of this mark.
class LaunchIcon extends StatelessWidget {
  const LaunchIcon({super.key});

  @override
  Widget build(BuildContext context) {
    // Match the platform splash and avoid compiling gradient shaders on the
    // first Android frame, including on software-rendered emulators.
    if (Platform.isAndroid) {
      return const Image(
        image: AssetImage(
          'android/app/src/main/res/drawable-nodpi/launch_orb.png',
        ),
        width: 288,
        height: 288,
        excludeFromSemantics: true,
      );
    }
    return Container(
      width: 112,
      height: 112,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(MusicTheme.panel),
        border: Border.all(color: MusicTheme.rim),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff343e46), Color(0xff171d25), Color(0xff080b10)],
        ),
        boxShadow: const [
          BoxShadow(
            color: Colors.black38,
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: const CustomPaint(painter: _OrbitPainter()),
    );
  }
}

class _OrbitPainter extends CustomPainter {
  const _OrbitPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(-.67);
    canvas.scale(1, .83);
    const bounds = Rect.fromLTRB(-44, -44, 44, 44);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 23;
    canvas.drawCircle(
      const Offset(-5, 6),
      31,
      ring
        ..color = Colors.black87
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawCircle(
      Offset.zero,
      31,
      ring
        ..maskFilter = null
        ..shader = const SweepGradient(
          colors: [
            Color(0xff202b39),
            Color(0xff74868b),
            Color(0xff253039),
            Color(0xff080c13),
            Color(0xff374655),
            Color(0xffa2b9be),
            Color(0xff404c5c),
            Color(0xff141922),
            Color(0xff202b39),
          ],
          stops: [0, .12, .19, .34, .49, .60, .68, .82, 1],
        ).createShader(bounds),
    );
    canvas.drawCircle(
      Offset.zero,
      31,
      ring
        ..shader = const RadialGradient(
          colors: [
            Color(0xff000307),
            Color(0xaf000306),
            Color(0x1900050f),
            Color(0x38cde9fa),
            Color(0x00000000),
            Color(0xb5000308),
            Color(0x997990a4),
          ],
          stops: [.43, .48, .62, .73, .82, .94, .98],
        ).createShader(bounds),
    );
    canvas.drawCircle(
      Offset.zero,
      42,
      ring
        ..strokeWidth = .8
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xffe9ffff), Color(0x00577586), Color(0xff97eac8)],
        ).createShader(bounds),
    );
    canvas.drawCircle(
      Offset.zero,
      14,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-.2, -.65),
          radius: .8,
          colors: [
            Color(0xff8999a5),
            Color(0xff28363f),
            Color(0xff10151a),
            Color(0xff020508),
          ],
        ).createShader(const Rect.fromLTRB(-14, -14, 14, 14)),
    );
  }

  @override
  bool shouldRepaint(_OrbitPainter oldDelegate) => false;
}
