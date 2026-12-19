import 'package:material_ui/material_ui.dart';

import 'liquid_glass.dart';
import 'music_theme.dart';
import 'music_motion.dart';

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(header: true, child: Text(title, style: MusicTheme.heading)),
        if (subtitle case final text?) ...[
          const SizedBox(height: 3),
          Text(
            text,
            style: MusicTheme.caption(context),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ],
    ),
  );
}

class LikeButton extends StatelessWidget {
  const LikeButton({super.key, required this.liked, required this.onPressed});

  final bool liked;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: liked ? 'Remove from liked songs' : 'Like song',
    onPressed: onPressed,
    icon: FavoriteGlyph(liked: liked),
  );
}

class FavoriteGlyph extends StatelessWidget {
  const FavoriteGlyph({super.key, required this.liked, this.reduced = false});

  final bool liked;
  final bool reduced;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: reduced || MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 440),
    reverseDuration: reduced || MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 120),
    transitionBuilder: favoriteTransition,
    child: Icon(
      liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      key: ValueKey(liked),
      size: 20,
      color: liked ? Theme.of(context).colorScheme.onSurface : null,
    ),
  );
}

class SongRow extends StatelessWidget {
  const SongRow({
    super.key,
    required this.title,
    required this.artist,
    required this.artwork,
    this.actions,
    this.onTap,
    this.active = false,
    this.leading,
    this.compact = false,
  });

  final String title;
  final String artist;
  final Widget artwork;
  final Widget? actions;
  final Widget? leading;
  final VoidCallback? onTap;
  final bool active;
  final bool compact;

  @override
  Widget build(BuildContext context) => Material(
    color: active
        ? Theme.of(context).colorScheme.primary.withValues(alpha: .15)
        : Colors.transparent,
    borderRadius: BorderRadius.circular(MusicTheme.cover),
    child: InkWell(
      borderRadius: BorderRadius.circular(MusicTheme.cover),
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 8, vertical: 5),
        child: Row(
          children: [
            ?leading,
            artwork,
            const SizedBox(width: MusicTheme.gap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: MusicTheme.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (artist.isNotEmpty)
                    Text(
                      artist,
                      style: MusicTheme.caption(context),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            ?actions,
          ],
        ),
      ),
    ),
  );
}

class CoverCard extends StatelessWidget {
  const CoverCard({
    super.key,
    required this.width,
    required this.artwork,
    required this.title,
    this.subtitle,
    this.actions,
    this.onTap,
  });

  final double width;
  final Widget artwork;
  final String title;
  final String? subtitle;
  final Widget? actions;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CoverInteraction(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              artwork,
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: MusicTheme.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (subtitle case final text?)
                          Text(
                            text,
                            style: MusicTheme.caption(context),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                  if (actions case final controls?)
                    IconButtonTheme(
                      data: IconButtonThemeData(
                        style: IconButton.styleFrom(
                          minimumSize: const Size(30, 42),
                          iconSize: 17,
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                      child: controls,
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class ArtistCircle extends StatelessWidget {
  const ArtistCircle({
    super.key,
    required this.name,
    this.coverPath,
    this.portraitAsset,
    this.onTap,
  });

  final String name;
  final String? coverPath;
  final String? portraitAsset;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => CoverInteraction(
    onTap: onTap,
    child: SizedBox(
      width: 144,
      child: Column(
        children: [
          if (portraitAsset case final image?)
            CircleAvatar(radius: 68, backgroundImage: AssetImage(image))
          else
            TrackArtwork(size: 136, radius: 68, path: coverPath),
          const SizedBox(height: 8),
          Text(
            name,
            style: MusicTheme.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text('Artist', style: MusicTheme.caption(context)),
        ],
      ),
    ),
  );
}

class SnapShelf extends StatelessWidget {
  const SnapShelf({
    super.key,
    required this.height,
    required this.itemCount,
    required this.itemBuilder,
    this.itemWidth = 150,
  });

  final double height;
  final int itemCount;
  final double itemWidth;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SizedBox(
      height: height,
      child: _ShelfPages(
        key: ValueKey((constraints.maxWidth, itemWidth)),
        fraction: ((itemWidth + 12) / constraints.maxWidth).clamp(.1, 1.0),
        itemCount: itemCount,
        itemBuilder: itemBuilder,
      ),
    ),
  );
}

class _ShelfPages extends StatefulWidget {
  const _ShelfPages({
    super.key,
    required this.fraction,
    required this.itemCount,
    required this.itemBuilder,
  });

  final double fraction;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  State<_ShelfPages> createState() => _ShelfPagesState();
}

class _ShelfPagesState extends State<_ShelfPages> {
  late final _controller = PageController(viewportFraction: widget.fraction);

  @override
  Widget build(BuildContext context) => PageView.builder(
    controller: _controller,
    padEnds: false,
    itemCount: widget.itemCount,
    itemBuilder: (context, index) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 12),
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: widget.itemBuilder(context, index),
      ),
    ),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}

typedef NavDestination = ({String label, IconData icon, IconData activeIcon});

class NavBar extends StatelessWidget {
  const NavBar({
    super.key,
    required this.destinations,
    required this.selected,
    required this.onSelected,
    required this.effects,
    required this.reduced,
  });

  final List<NavDestination> destinations;
  final int selected;
  final ValueChanged<int> onSelected;
  final bool effects;
  final bool reduced;

  @override
  Widget build(BuildContext context) => LiquidGlassContainer(
    radius: MusicTheme.panel,
    effects: effects,
    blurSigma: MusicTheme.blur,
    strength: 1,
    padding: const EdgeInsets.all(4),
    child: SizedBox(
      height: 48,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth / destinations.length;
          final scheme = Theme.of(context).colorScheme;
          return Stack(
            children: [
              AnimatedPositionedDirectional(
                start: selected * width + 2,
                top: 2,
                bottom: 2,
                width: width - 4,
                duration: reduced ? Duration.zero : MusicTheme.motion,
                curve: Curves.easeInOutCubicEmphasized,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    color: scheme.onSurface.withValues(alpha: .15),
                    border: Border.all(
                      color: scheme.onSurface.withValues(alpha: .17),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (var index = 0; index < destinations.length; index++)
                    Expanded(
                      child: Semantics(
                        label: destinations[index].label,
                        selected: selected == index,
                        button: true,
                        child: Tooltip(
                          message: destinations[index].label,
                          excludeFromSemantics: true,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(24),
                            onTap: () => onSelected(index),
                            child: Center(
                              child: DestinationMotion(
                                selected: selected == index,
                                child: Icon(
                                  selected == index
                                      ? destinations[index].activeIcon
                                      : destinations[index].icon,
                                  color: selected == index
                                      ? scheme.primary
                                      : scheme.onSurface.withValues(alpha: .88),
                                  size: 22,
                                  shadows: [
                                    Shadow(
                                      color: scheme.surface.withValues(
                                        alpha: .8,
                                      ),
                                      blurRadius: 5,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    ),
  );
}

class MusicDetailPage extends StatelessWidget {
  const MusicDetailPage({
    super.key,
    required this.title,
    required this.body,
    this.dock,
    this.titleAction,
  });

  final String title;
  final Widget body;
  final Widget? dock;
  final Widget? titleAction;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        title,
        style: MusicTheme.heading,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      actions: [?titleAction],
      backgroundColor: Theme.of(context).colorScheme.surface,
      surfaceTintColor: Colors.transparent,
    ),
    body: SafeArea(
      top: false,
      child: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: MusicTheme.edge),
              child: body,
            ),
          ),
          ?dock,
        ],
      ),
    ),
  );
}
