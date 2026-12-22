import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';

import 'glass_optics.dart';
import 'music_theme.dart';

const motionDuration = Duration(milliseconds: 340);

/// Keep layout and tap targets stable while a composition loads.
class _Vector extends StatelessWidget {
  const _Vector(
    this.name,
    this.size,
    this.color,
    this.fallback, {
    this.controller,
  });
  final String name;
  final double size;
  final Color color;
  final Widget fallback;
  final Animation<double>? controller;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: Lottie.asset(
        'assets/motion/$name.json',
        controller: controller,
        frameRate: FrameRate.composition,
        delegates: LottieDelegates(
          values: [
            ValueDelegate.color(const ['**', 'Ink'], value: color),
          ],
        ),
        frameBuilder: (_, child, composition) =>
            composition == null ? fallback : child,
        errorBuilder: (_, _, _) => fallback,
      ),
    ),
  );
}

/// Reverse the same shape animation if playback is toggled mid-transition.
class TransportGlyph extends StatefulWidget {
  const TransportGlyph({
    super.key,
    required this.playing,
    required this.size,
    required this.color,
  });
  final bool playing;
  final double size;
  final Color color;
  @override
  State<TransportGlyph> createState() => _TransportGlyphState();
}

class _TransportGlyphState extends State<TransportGlyph>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    value: widget.playing ? 1 : 0,
  );
  bool _reduced = false;
  GlassQuality _quality = GlassQuality.balanced;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    _quality = GlassScope.qualityOf(context);
    if (_reduced || _quality != GlassQuality.ultra) {
      _progress.value = widget.playing ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(TransportGlyph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing == widget.playing) return;
    if (_reduced || _quality != GlassQuality.ultra) {
      _progress.value = widget.playing ? 1 : 0;
    } else if (widget.playing) {
      _progress.forward();
    } else {
      _progress.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final icon = Icon(
      widget.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
      key: ValueKey(widget.playing),
      size: widget.size,
      color: widget.color,
    );
    if (_reduced || _quality == GlassQuality.performance) return icon;
    if (_quality == GlassQuality.balanced) {
      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 160),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween(begin: .82, end: 1.0).animate(anim),
            child: child,
          ),
        ),
        child: icon,
      );
    }
    return _Vector(
      'transport',
      widget.size,
      widget.color,
      icon,
      controller: _progress,
    );
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }
}

class MusicWave extends StatelessWidget {
  const MusicWave({
    super.key,
    this.size = 22,
    this.color,
    this.label = 'Loading',
  });
  final double size;
  final Color? color;
  final String label;
  @override
  Widget build(BuildContext context) {
    final ink = color ?? Theme.of(context).colorScheme.primary;
    final quality = GlassScope.qualityOf(context);
    final fallback = Icon(Icons.graphic_eq_rounded, size: size, color: ink);
    return Semantics(
      label: label,
      child:
          MediaQuery.disableAnimationsOf(context) ||
              quality == GlassQuality.performance
          ? fallback
          : _Vector('wave', size, ink, fallback),
    );
  }
}

Widget favoriteTransition(Widget child, Animation<double> animation) {
  final liked = child.key == const ValueKey(true);
  final pop = animation.drive(
    CurveTween(curve: liked ? Curves.easeOutBack : Curves.easeOutCubic),
  );
  return Builder(
    builder: (context) {
      final quality = GlassScope.qualityOf(context);
      final showSparks =
          liked &&
          quality == GlassQuality.ultra &&
          !MediaQuery.disableAnimationsOf(context);
      return Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          if (showSparks)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: animation,
                  builder: (context, sparks) =>
                      animation.status == AnimationStatus.forward
                      ? sparks!
                      : const SizedBox.shrink(),
                  child: OverflowBox(
                    minWidth: 42,
                    maxWidth: 42,
                    minHeight: 42,
                    maxHeight: 42,
                    child: _Vector(
                      'sparks',
                      42,
                      Theme.of(context).colorScheme.primary,
                      const SizedBox.shrink(),
                      controller: animation,
                    ),
                  ),
                ),
              ),
            ),
          if (quality == GlassQuality.performance)
            FadeTransition(opacity: animation, child: child)
          else
            ScaleTransition(scale: pop, child: child),
        ],
      );
    },
  );
}

/// Shared desktop and mobile page transition. Uses GPU FadeTransition (no
/// full-screen Opacity saveLayer) so 120Hz switches stay smooth on mobile GPUs.
Widget pageTransition(
  Widget child,
  Animation<double> animation, {
  GlassQuality quality = GlassQuality.ultra,
}) {
  final entering = animation.status != AnimationStatus.reverse;
  final faded = FadeTransition(opacity: animation, child: child);
  if (quality == GlassQuality.performance) {
    return IgnorePointer(ignoring: !entering, child: faded);
  }
  return IgnorePointer(
    ignoring: !entering,
    child: AnimatedBuilder(
      animation: animation,
      child: faded,
      builder: (_, page) {
        final t = animation.value.clamp(0.0, 1.0);
        final offsetY =
            (quality == GlassQuality.ultra ? 14 : 7) *
            (entering ? 1 : -0.35) *
            (1 - t);
        final scale = quality == GlassQuality.ultra && entering
            ? 0.975 + 0.025 * t
            : 1.0;
        return Transform.translate(
          offset: Offset(0, offsetY),
          child: scale == 1.0 ? page : Transform.scale(scale: scale, child: page),
        );
      },
    ),
  );
}

/// Directional shared-axis horizontal transition tuned per UI quality tier.
/// Uses GPU FadeTransition to avoid offscreen Opacity saveLayer stalls.
Widget horizontalPageTransition(
  Widget child,
  Animation<double> animation,
  int direction, {
  GlassQuality quality = GlassQuality.ultra,
}) {
  final dir = direction == 0 ? 1 : direction.sign;
  final entering = animation.status != AnimationStatus.reverse;
  final faded = FadeTransition(opacity: animation, child: child);
  if (quality == GlassQuality.performance) {
    return IgnorePointer(ignoring: !entering, child: faded);
  }
  return IgnorePointer(
    ignoring: !entering,
    child: AnimatedBuilder(
      animation: animation,
      child: faded,
      builder: (_, page) {
        final t = animation.value.clamp(0.0, 1.0);
        final travel = quality == GlassQuality.ultra ? 0.14 : 0.07;
        final dx = entering
            ? dir * travel * (1 - t)
            : -dir * travel * 0.65 * (1 - t);
        final scale = quality == GlassQuality.ultra ? 0.975 + 0.025 * t : 1.0;
        return FractionalTranslation(
          translation: Offset(dx, 0),
          child: scale == 1.0
              ? page
              : Transform.scale(scale: scale, child: page),
        );
      },
    ),
  );
}

class ArtworkTransition extends StatelessWidget {
  const ArtworkTransition({
    super.key,
    required this.track,
    required this.child,
  });
  final String? track;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final quality = GlassScope.qualityOf(context);
    if (MediaQuery.disableAnimationsOf(context) ||
        quality == GlassQuality.performance) {
      return child;
    }
    final ultra = quality == GlassQuality.ultra;
    return AnimatedSwitcher(
      duration: Duration(milliseconds: ultra ? 340 : 200),
      reverseDuration: Duration(milliseconds: ultra ? 190 : 120),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ultra
            ? ScaleTransition(
                scale: Tween(begin: .93, end: 1.0).animate(animation),
                child: child,
              )
            : child,
      ),
      child: KeyedSubtree(key: ValueKey(track), child: child),
    );
  }
}

class DestinationMotion extends StatelessWidget {
  const DestinationMotion({
    super.key,
    required this.selected,
    required this.child,
  });
  final bool selected;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final quality = GlassScope.qualityOf(context);
    if (MediaQuery.disableAnimationsOf(context) ||
        quality == GlassQuality.performance) {
      return child;
    }
    return TweenAnimationBuilder<double>(
      duration: quality == GlassQuality.ultra
          ? motionDuration
          : const Duration(milliseconds: 180),
      curve: quality == GlassQuality.ultra
          ? Curves.easeOutBack
          : Curves.easeOutCubic,
      tween: Tween(end: selected ? 1.0 : 0.0),
      builder: (_, t, icon) => Transform.translate(
        offset: Offset(0, (quality == GlassQuality.ultra ? -1.4 : -0.6) * t),
        child: Transform.scale(
          scale: 1 + (quality == GlassQuality.ultra ? .12 : .06) * t,
          child: icon,
        ),
      ),
      child: child,
    );
  }
}

class CoverInteraction extends StatefulWidget {
  const CoverInteraction({super.key, required this.child, required this.onTap});
  final Widget child;
  final VoidCallback? onTap;
  @override
  State<CoverInteraction> createState() => _CoverInteractionState();
}

class _CoverInteractionState extends State<CoverInteraction> {
  bool _pressed = false;
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    final quality = GlassScope.qualityOf(context);
    final reduced =
        MediaQuery.disableAnimationsOf(context) ||
        quality == GlassQuality.performance;
    final ink = InkWell(
      onTap: widget.onTap,
      onHighlightChanged: reduced ? null : (v) => setState(() => _pressed = v),
      onHover: reduced || quality != GlassQuality.ultra
          ? null
          : (v) => setState(() => _hover = v),
      borderRadius: BorderRadius.circular(MusicTheme.cover),
      child: widget.child,
    );
    if (reduced || widget.onTap == null) return ink;
    final ultra = quality == GlassQuality.ultra;
    return AnimatedScale(
      scale: _pressed
          ? (ultra ? .952 : .975)
          : _hover
          ? 1.022
          : 1,
      duration: Duration(milliseconds: _pressed ? 90 : (ultra ? 260 : 160)),
      curve: _pressed ? Curves.easeOut : Curves.easeOutCubic,
      child: ink,
    );
  }
}

/// Follow a swipe without rebuilding the player, then return to centre.
/// The player retains ownership of the skip and dismiss thresholds.
class ArtworkDrag extends StatefulWidget {
  const ArtworkDrag({
    super.key,
    required this.child,
    required this.onHorizontalDragEnd,
    this.onVerticalDragEnd,
    required this.reduced,
  });
  final Widget child;
  final GestureDragEndCallback onHorizontalDragEnd;
  final GestureDragEndCallback? onVerticalDragEnd;
  final bool reduced;
  @override
  State<ArtworkDrag> createState() => _ArtworkDragState();
}

class _ArtworkDragState extends State<ArtworkDrag>
    with SingleTickerProviderStateMixin {
  late final AnimationController _drag;

  @override
  void initState() {
    super.initState();
    _drag = AnimationController(vsync: this, lowerBound: -1, value: 0);
  }

  void _reset() {
    if (_drag.value != 0) {
      _drag.animateTo(
        0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final quality = GlassScope.qualityOf(context);
    final reduced =
        widget.reduced ||
        MediaQuery.disableAnimationsOf(context) ||
        quality == GlassQuality.performance;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragEnd: widget.onVerticalDragEnd,
      onHorizontalDragUpdate: reduced
          ? null
          : (details) => _drag.value += details.delta.dx / 160,
      onHorizontalDragCancel: _reset,
      onHorizontalDragEnd: (details) {
        _reset();
        widget.onHorizontalDragEnd(details);
      },
      child: reduced
          ? widget.child
          : AnimatedBuilder(
              animation: _drag,
              child: widget.child,
              builder: (_, child) => Transform.translate(
                offset: Offset(
                  (quality == GlassQuality.ultra ? 34 : 18) * _drag.value,
                  0,
                ),
                child: quality == GlassQuality.ultra
                    ? Transform.rotate(
                        angle: _drag.value * .045,
                        child: child,
                      )
                    : child,
              ),
            ),
    );
  }

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }
}
