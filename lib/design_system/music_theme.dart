import 'package:material_ui/material_ui.dart';

abstract final class MusicTheme {
  static const canvas = Color(0xff000000);
  static const slate = Color(0xff151b20);
  static const card = Color(0xff191b1e);
  static const white = Color(0xffffffff);
  static const muted = Color(0xff999999);
  static const rim = Color(0x33ffffff);
  static const edge = 16.0;
  static const cover = 14.0;
  static const panel = 28.0;
  static const gap = 12.0;
  static const blur = 22.0;
  static const motion = Duration(milliseconds: 280);

  static const heading = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 23,
    fontWeight: FontWeight.w800,
    letterSpacing: -.65,
  );
  static const title = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 15,
    fontWeight: FontWeight.w600,
  );
  static TextStyle caption(BuildContext context) => TextStyle(
    fontFamily: 'Roboto',
    fontSize: 13,
    color: Theme.of(context).colorScheme.onSurfaceVariant,
  );
}
