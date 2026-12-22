import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'liquid_glass.dart' show RevolvixMark;

class LaunchIcon extends StatelessWidget {
  const LaunchIcon({super.key});

  @override
  Widget build(BuildContext context) {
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
    return const RevolvixMark(size: 112);
  }
}
