import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../design_system/liquid_glass.dart';
import '../design_system/music_theme.dart';

const musicCategories = <(String, Color, String)>[
  ('Chill & Relax', Color(0xff17686c), 'chill music'),
  ('On The Road', Color(0xff3158aa), 'road trip songs'),
  ('Pure Energy', Color(0xffb14a26), 'workout songs'),
  ('Feel Good', Color(0xff8b6214), 'feel good songs'),
  ('Focus & Study', Color(0xff366943), 'study music'),
  ('Gaming Beats', Color(0xff17634b), 'gaming beats'),
  ('Party & Dance', Color(0xff6346a4), 'dance hits'),
  ('Love & Romance', Color(0xffa6365f), 'love songs'),
  ('Sad & Melancholy', Color(0xff2b6488), 'sad songs'),
  ('Night & Sleep', Color(0xff483e81), 'sleep music'),
  ('Bhojpuri', Color(0xff9b4937), 'Bhojpuri'),
  ('Classical', Color(0xff3f6573), 'classical music'),
  ('Country & Folk', Color(0xff916238), 'country folk'),
  ('Decades', Color(0xff824673), 'throwback hits'),
  ('Hip-Hop & Rap', Color(0xff54612f), 'hip-hop rap'),
  ('Spiritual & Divine', Color(0xff936024), 'devotional songs'),
  ('Family', Color(0xff3563a1), 'family songs'),
  ('Ghazal/Sufi', Color(0xff795655), 'ghazal sufi'),
  ('Gujarati', Color(0xff3c7760), 'Gujarati'),
];

class BrowseCategory extends StatelessWidget {
  const BrowseCategory({
    super.key,
    required this.category,
    this.coverPath,
    required this.onTap,
  });

  final (String, Color, String) category;
  final String? coverPath;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: category.$2,
    borderRadius: BorderRadius.circular(MusicTheme.cover),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            right: -5,
            bottom: -13,
            child: Transform.rotate(
              angle: math.pi / 10,
              child: TrackArtwork(size: 58, radius: 9, path: coverPath),
            ),
          ),
          Positioned.fill(
            child: Align(
              alignment: AlignmentDirectional.topStart,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(12, 11, 49, 6),
                child: Text(
                  category.$1,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: MusicTheme.title.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
