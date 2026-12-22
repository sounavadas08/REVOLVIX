import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'glass_optics.dart';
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

class NavBar extends StatefulWidget {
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
  State<NavBar> createState() => _NavBarState();
}

class _NavBarState extends State<NavBar> with TickerProviderStateMixin {
  late final AnimationController _pos = AnimationController.unbounded(
    vsync: this,
    value: widget.selected.clamp(0, widget.destinations.length - 1).toDouble(),
  );
  late final AnimationController _lift = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
    value: 0,
  );
  late final AnimationController _ripple = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 480),
    value: 1,
  );
  late final AnimationController _bounce = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    value: 1,
  );
  bool _dragging = false;
  int _lastTickIndex = -1;
  double _lastDragVelocity = 0;
  double _pendingVelocity = 0;

  // Underdamped spring in Ultra delivers liquid overshoot & bounce;
  // Balanced uses a calmer critically damped spring with minimal motion.
  static const _ultraSpring = SpringDescription(
    mass: 1.0,
    stiffness: 300.0,
    damping: 17.5,
  );
  static const _balancedSpring = SpringDescription(
    mass: 1.0,
    stiffness: 420.0,
    damping: 32.0,
  );

  GlassQuality get _quality => GlassScope.qualityOf(context);
  bool get _isUltra => _quality == GlassQuality.ultra;
  bool get _isPerformance => _quality == GlassQuality.performance;

  bool get _reduced =>
      widget.reduced ||
      MediaQuery.disableAnimationsOf(context) ||
      _isPerformance;

  @override
  void didUpdateWidget(covariant NavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dragging && oldWidget.selected != widget.selected) {
      final target = widget.selected
          .clamp(0, widget.destinations.length - 1)
          .toDouble();
      if (_reduced) {
        _pos.value = target;
        _lift.value = 0;
        _ripple.value = 1;
        _bounce.value = 1;
      } else {
        _pulseAndSnap(target, initialVelocity: _pendingVelocity);
        _pendingVelocity = 0;
      }
    }
  }

  void _triggerRipple() {
    if (_reduced || !_isUltra) return;
    _ripple.forward(from: 0);
    _bounce.forward(from: 0);
  }

  void _pulseAndSnap(double target, {required double initialVelocity}) {
    final simulation = SpringSimulation(
      _isUltra ? _ultraSpring : _balancedSpring,
      _pos.value,
      target,
      _isUltra ? initialVelocity : 0,
    );
    if (_isUltra) _lift.forward();
    _triggerRipple();
    _pos.animateWith(simulation).whenComplete(() {
      if (mounted && !_dragging) _lift.reverse();
    });
  }

  void _handleDragStart(DragStartDetails details, double trackWidth) {
    if (_reduced || trackWidth <= 0) return;
    _dragging = true;
    _lastDragVelocity = 0;
    _lastTickIndex = _pos.value.round().clamp(
      0,
      widget.destinations.length - 1,
    );
    _pos.stop();
    if (_isUltra) _lift.forward();
    _updateDragPosition(details.localPosition.dx, trackWidth);
  }

  void _handleDragUpdate(DragUpdateDetails details, double trackWidth) {
    if (!_dragging || trackWidth <= 0) return;
    final slot = trackWidth / widget.destinations.length;
    _lastDragVelocity = (details.primaryDelta ?? 0) / slot;
    _updateDragPosition(details.localPosition.dx, trackWidth);
  }

  void _updateDragPosition(double dx, double trackWidth) {
    final count = widget.destinations.length;
    final slot = trackWidth / count;
    final next = ((dx - slot * 0.5) / slot).clamp(0.0, (count - 1).toDouble());
    _pos.value = next;
    final hovered = next.round().clamp(0, count - 1);
    if (hovered != _lastTickIndex) {
      _lastTickIndex = hovered;
      HapticFeedback.selectionClick();
    }
  }

  void _handleDragEnd(DragEndDetails details, double trackWidth) {
    if (!_dragging) return;
    _dragging = false;
    final count = widget.destinations.length;
    final slot = trackWidth > 0 ? trackWidth / count : 1.0;
    final velocity = (details.primaryVelocity ?? 0) / slot;
    final targetIndex = (_pos.value + (velocity * 0.06).clamp(-0.6, 0.6))
        .round()
        .clamp(0, count - 1);
    _lastDragVelocity = 0;
    if (_reduced) {
      _pos.value = targetIndex.toDouble();
      _lift.value = 0;
    } else if (targetIndex == widget.selected) {
      _pulseAndSnap(
        targetIndex.toDouble(),
        initialVelocity: velocity.clamp(-14.0, 14.0),
      );
    } else {
      _pendingVelocity = velocity.clamp(-14.0, 14.0);
    }
    if (targetIndex != widget.selected) {
      widget.onSelected(targetIndex);
    }
  }

  void _handleDragCancel() {
    if (!_dragging) return;
    _dragging = false;
    _lastDragVelocity = 0;
    _pulseAndSnap(
      widget.selected.clamp(0, widget.destinations.length - 1).toDouble(),
      initialVelocity: 0,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = GlassScope.of(context);
    final quality = scope?.quality ?? GlassQuality.balanced;
    final performance = quality == GlassQuality.performance;
    final ultra = quality == GlassQuality.ultra;
    final glassEnabled =
        widget.effects &&
        !performance &&
        (scope?.enabled ?? true) &&
        !MediaQuery.highContrastOf(context);
    final light = Theme.of(context).brightness == Brightness.light;
    final scheme = Theme.of(context).colorScheme;
    final count = widget.destinations.length;
    const barHeight = 56.0;
    const pad = 4.0;
    final radius = barHeight / 2;
    // Neutral low-alpha translucent glass lets live blurred artwork colors shine
    // straight through the entire pill without opaque mud or shader edge bleed.
    final housingColors = light
        ? const [Color(0x52ffffff), Color(0x38f2f3f7), Color(0x46e6e8ef)]
        : const [Color(0x28ffffff), Color(0x1614151a), Color(0x220c0d11)];

    return AnimatedBuilder(
      animation: _bounce,
      builder: (context, child) {
        final b = _reduced || !ultra ? 1.0 : _bounce.value;
        // Tactile droplet micro-bounce on the floating bar itself (Ultra only).
        final pillScale = b >= 1.0
            ? 1.0
            : 1.0 + math.sin(b * math.pi * 2.0) * (1.0 - b) * 0.026;
        return pillScale == 1.0
            ? child!
            : Transform.scale(scale: pillScale, child: child);
      },
      child: SizedBox(
        height: barHeight,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final innerWidth = (constraints.maxWidth - pad * 2).clamp(
              1.0,
              10000.0,
            );
            final slotWidth = innerWidth / count;

            return GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: (d) => _handleDragStart(d, innerWidth),
              onHorizontalDragUpdate: (d) => _handleDragUpdate(d, innerWidth),
              onHorizontalDragEnd: (d) => _handleDragEnd(d, innerWidth),
              onHorizontalDragCancel: _handleDragCancel,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // Housing: Performance = solid elevated pill; Balanced = frosted blur;
                  // Ultra = luminous frosted glass + bouncy ripple lens.
                  Positioned.fill(
                    child: LiquidGlassContainer(
                      radius: radius,
                      effects: widget.effects && !performance,
                      blurSigma: 12,
                      strength: 0,
                      opticalRim: glassEnabled,
                      borderColor: light
                          ? const Color(0x66ffffff)
                          : const Color(0x28ffffff),
                      surfaceColors: glassEnabled ? housingColors : null,
                      child: const SizedBox.expand(),
                    ),
                  ),
                  // Performance tier uses a basic crisp slide with zero spring/ripple layers.
                  if (performance)
                    AnimatedPositionedDirectional(
                      start: pad + widget.selected.clamp(0, count - 1) * slotWidth,
                      top: pad,
                      bottom: pad,
                      width: slotWidth,
                      duration: widget.reduced || MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 140),
                      curve: Curves.easeOut,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular((barHeight - pad * 2) / 2),
                            color: scheme.onSurface.withValues(alpha: .14),
                          ),
                        ),
                      ),
                    )
                  else
                    // Elastic bouncy frosted bubble + expanding ripple pulse (Ultra)
                    // or clean minimal sliding frosted highlight (Balanced).
                    AnimatedBuilder(
                      animation: Listenable.merge([_pos, _lift, _ripple]),
                      builder: (context, _) {
                        final lift = _reduced || !ultra ? 0.0 : _lift.value;
                        final ripple = _reduced || !ultra ? 1.0 : _ripple.value;
                        final pos = _pos.value.clamp(0.0, (count - 1).toDouble());
                        final velocity = _reduced || !ultra
                            ? 0.0
                            : (_dragging
                                  ? (_lastDragVelocity.abs() * 34).clamp(
                                      0.0,
                                      24.0,
                                    )
                                  : (_pos.velocity.abs() * 3.6).clamp(
                                      0.0,
                                      26.0,
                                    ));
                        final rippleSwell = ripple >= 1.0
                            ? 0.0
                            : math.sin(ripple * math.pi) * (1.0 - ripple) * 5.0;
                        final lensWidth =
                            (slotWidth + velocity + rippleSwell * 1.4).clamp(
                              slotWidth,
                              innerWidth + 4,
                            );
                        final centerX = pad + (pos + 0.5) * slotWidth;
                        final maxLeft =
                            constraints.maxWidth - pad / 2 - lensWidth;
                        final left = (centerX - lensWidth / 2).clamp(
                          pad / 2,
                          maxLeft < pad / 2 ? pad / 2 : maxLeft,
                        );
                        final squash = (velocity * 0.06).clamp(0.0, 1.8);
                        final verticalPop =
                            (1.5 * lift + rippleSwell * 0.45) - squash;
                        final lensTop = pad - verticalPop;
                        final lensBottom = pad - verticalPop;
                        final lensHeight = (barHeight - lensTop - lensBottom)
                            .clamp(24.0, 68.0);
                        final lensRadius = lensHeight / 2;
                        final corners = BorderRadius.circular(lensRadius);

                        return PositionedDirectional(
                          start: left,
                          top: lensTop,
                          bottom: lensBottom,
                          width: lensWidth,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: corners,
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: glassEnabled
                                      ? (light
                                            ? [
                                                Colors.white.withValues(
                                                  alpha: .68 + .14 * lift,
                                                ),
                                                Colors.white.withValues(
                                                  alpha: .38 + .08 * lift,
                                                ),
                                              ]
                                            : [
                                                Colors.white.withValues(
                                                  alpha: .20 + .08 * lift,
                                                ),
                                                Colors.white.withValues(
                                                  alpha: .12 + .05 * lift,
                                                ),
                                              ])
                                      : [
                                          scheme.onSurface.withValues(
                                            alpha: .16,
                                          ),
                                          scheme.onSurface.withValues(
                                            alpha: .12,
                                          ),
                                        ],
                                ),
                                border: glassEnabled
                                    ? null
                                    : Border.all(
                                        color: scheme.onSurface.withValues(
                                          alpha: .20,
                                        ),
                                      ),
                              ),
                              child: glassEnabled
                                  ? CustomPaint(
                                      painter: LensRim(
                                        radius: lensRadius,
                                        light: light,
                                        lift: lift,
                                        ripple: ripple,
                                      ),
                                    )
                                  : null,
                            ),
                          ),
                        );
                      },
                    ),
                  // Clean centered icons only (matching the sleek floating dock).
                  Positioned.fill(
                    child: Padding(
                      padding: const EdgeInsets.all(pad),
                      child: AnimatedBuilder(
                        animation: Listenable.merge([_pos, _lift, _ripple]),
                        builder: (context, _) {
                          final pos = _pos.value;
                          final ripple = _reduced ? 1.0 : _ripple.value;
                          final bouncePulse = ripple >= 1.0
                              ? 0.0
                              : math.sin(ripple * math.pi) *
                                    (1.0 - ripple) *
                                    0.18;
                          return Row(
                            children: [
                              for (var index = 0; index < count; index++)
                                Expanded(
                                  child: Semantics(
                                    label: widget.destinations[index].label,
                                    selected: widget.selected == index,
                                    button: true,
                                    child: Tooltip(
                                      message: widget.destinations[index].label,
                                      excludeFromSemantics: true,
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(24),
                                        splashColor: Colors.transparent,
                                        highlightColor: Colors.transparent,
                                        onTap: () {
                                          HapticFeedback.selectionClick();
                                          if (index == widget.selected) {
                                            _triggerRipple();
                                          }
                                          widget.onSelected(index);
                                        },
                                        child: Builder(
                                          builder: (_) {
                                            final closeness =
                                                (1.0 - (pos - index).abs())
                                                    .clamp(0.0, 1.0);
                                            final active =
                                                widget.selected == index;
                                            final color = Color.lerp(
                                              scheme.onSurface.withValues(
                                                alpha: .58,
                                              ),
                                              scheme.onSurface,
                                              _dragging
                                                  ? closeness
                                                  : (active ? 1.0 : 0.0),
                                            )!;
                                            final scale =
                                                1.0 +
                                                (active ? bouncePulse : 0.0) +
                                                (_dragging
                                                    ? 0.08 * closeness
                                                    : 0.0);
                                            return Center(
                                              child: Transform.scale(
                                                scale: scale,
                                                child: Icon(
                                                  active
                                                      ? widget
                                                            .destinations[index]
                                                            .activeIcon
                                                      : widget
                                                            .destinations[index]
                                                            .icon,
                                                  color: color,
                                                  size: 22,
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    _pos.dispose();
    _lift.dispose();
    _ripple.dispose();
    _bounce.dispose();
    super.dispose();
  }
}

class LiquidGlassToggle extends StatefulWidget {
  const LiquidGlassToggle({
    super.key,
    required this.value,
    required this.label,
    this.onChanged,
  });

  final bool value;
  final String label;
  final ValueChanged<bool>? onChanged;

  @override
  State<LiquidGlassToggle> createState() => _LiquidGlassToggleState();
}

class _LiquidGlassToggleState extends State<LiquidGlassToggle>
    with SingleTickerProviderStateMixin {
  bool _held = false;
  double? _dragPos;
  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  void _setHeld(bool held) {
    if (_held == held) return;
    _held = held;
    final reduced =
        MediaQuery.disableAnimationsOf(context) ||
        GlassScope.qualityOf(context) == GlassQuality.performance;
    if (reduced) {
      _press.value = held ? 1 : 0;
    } else if (held) {
      _press.forward();
    } else {
      _press.reverse();
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    final quality = GlassScope.qualityOf(context);
    final ultra = quality == GlassQuality.ultra;
    final performance = quality == GlassQuality.performance;
    final reduced = MediaQuery.disableAnimationsOf(context) || performance;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final activeColor = Theme.of(context).colorScheme.primary;
    const width = 56.0;
    const height = 32.0;
    const pad = 3.0;
    final pos = (_dragPos ?? (widget.value ? 1.0 : 0.0)).clamp(0.0, 1.0);
    final trackColor = Color.lerp(
      dark ? const Color(0xff3a3c42) : const Color(0xffd2d4da),
      activeColor,
      pos,
    )!;

    return Semantics(
      label: widget.label,
      toggled: widget.value,
      enabled: enabled,
      child: Listener(
        onPointerDown: enabled ? (_) => _setHeld(true) : null,
        onPointerUp: enabled ? (_) => _setHeld(false) : null,
        onPointerCancel: (_) => _setHeld(false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? () => widget.onChanged?.call(!widget.value) : null,
          onHorizontalDragStart: enabled
              ? (_) {
                  _setHeld(true);
                  _dragPos = widget.value ? 1.0 : 0.0;
                }
              : null,
          onHorizontalDragUpdate: enabled
              ? (details) {
                  setState(() {
                    _dragPos = ((_dragPos ?? (widget.value ? 1.0 : 0.0)) +
                            details.delta.dx / (width - height))
                        .clamp(0.0, 1.0);
                  });
                }
              : null,
          onHorizontalDragEnd: enabled
              ? (_) {
                  final next = (_dragPos ?? (widget.value ? 1.0 : 0.0)) >= 0.5;
                  _dragPos = null;
                  _setHeld(false);
                  if (next != widget.value) widget.onChanged?.call(next);
                }
              : null,
          onHorizontalDragCancel: () {
            _dragPos = null;
            _setHeld(false);
          },
          child: Opacity(
          opacity: enabled ? 1.0 : 0.5,
          child: SizedBox(
            width: width,
            height: height,
            child: AnimatedBuilder(
              animation: _press,
              builder: (context, _) {
                final press = ultra && !reduced ? _press.value : 0.0;
                // WWDC25 Demo #5: solid white thumb stretches into a clear
                // magnifying glass capsule picking up the green active track.
                final thumbW = (height - pad * 2) + 8.0 + 10.0 * press;
                final thumbH = (height - pad * 2) + 4.0 * press;
                final maxX = width - pad - thumbW;
                final left = pad + pos * (maxX - pad);
                final glassThumb = press > 0.05;
                final thumbColor = Color.lerp(
                  Colors.white,
                  Colors.white.withValues(alpha: 0.24),
                  press,
                )!;
                final thumbRim = Color.lerp(
                  const Color(0x00ffffff),
                  const Color(0xd8ffffff),
                  press,
                )!;
                final pickupTint = Color.alphaBlend(
                  activeColor.withValues(alpha: 0.28 * pos * press),
                  thumbColor,
                );
                final thumb = DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(thumbH / 2),
                    color: glassThumb ? pickupTint : Colors.white,
                    border: glassThumb
                        ? Border.all(color: thumbRim, width: 1.0)
                        : null,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: 0.20 + 0.10 * press,
                        ),
                        blurRadius: 4 + 6 * press,
                        offset: Offset(0, 1.5 + 1.5 * press),
                      ),
                    ],
                  ),
                );
                return Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.centerLeft,
                  children: [
                    AnimatedContainer(
                      duration: reduced
                          ? Duration.zero
                          : const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      width: width,
                      height: height,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(height / 2),
                        color: trackColor,
                        border: Border.all(
                          color: Colors.white.withValues(
                            alpha: dark ? 0.12 : 0.35,
                          ),
                          width: 0.8,
                        ),
                      ),
                    ),
                    AnimatedPositioned(
                      duration: _dragPos != null || reduced
                          ? Duration.zero
                          : Duration(milliseconds: ultra ? 220 : 140),
                      curve: ultra ? Curves.easeOutBack : Curves.easeOutCubic,
                      left: left,
                      top: (height - thumbH) / 2,
                      width: thumbW,
                      height: thumbH,
                      child: glassThumb
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(thumbH / 2),
                              child: GlassBackdrop(
                                radius: thumbH / 2,
                                strength: 0.85 * press,
                                blur: 4.0 * press,
                                dispersion: 0,
                                child: thumb,
                              ),
                            )
                          : thumb,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        ),
      ),
    );
  }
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
