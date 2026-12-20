import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';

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
        frameRate: FrameRate.max,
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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced) _progress.value = widget.playing ? 1 : 0;
  }

  @override
  void didUpdateWidget(TransportGlyph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing == widget.playing) return;
    if (_reduced) {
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
      size: widget.size,
      color: widget.color,
    );
    return _reduced
        ? icon
        : _Vector(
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
    final fallback = Icon(Icons.graphic_eq_rounded, size: size, color: ink);
    return Semantics(
      label: label,
      child: MediaQuery.disableAnimationsOf(context)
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
  return Stack(
    clipBehavior: Clip.none,
    alignment: Alignment.center,
    children: [
      if (liked)
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: animation,
              builder: (context, sparks) =>
                  animation.status == AnimationStatus.forward &&
                      !MediaQuery.disableAnimationsOf(context)
                  ? sparks!
                  : const SizedBox.shrink(),
              child: Builder(
                builder: (context) => OverflowBox(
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
        ),
      ScaleTransition(scale: pop, child: child),
    ],
  );
}

/// Shared desktop and mobile page transition. Outgoing pages ignore taps.
Widget pageTransition(Widget child, Animation<double> animation) {
  return AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (_, page) {
      final entering = animation.status != AnimationStatus.reverse;
      final t = animation.value;
      return IgnorePointer(
        ignoring: !entering,
        child: Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (entering ? 14 : -6) * (1 - t)),
            child: page,
          ),
        ),
      );
    },
  );
}

/// Directional horizontal slide mirroring the Liquid Glass pill lens motion.
Widget horizontalPageTransition(
  Widget child,
  Animation<double> animation,
  int direction,
) {
  final dir = direction == 0 ? 1 : direction.sign;
  return AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (_, page) {
      final entering = animation.status != AnimationStatus.reverse;
      final t = animation.value;
      final dx = entering ? dir * 0.24 * (1 - t) : -dir * 0.18 * (1 - t);
      return IgnorePointer(
        ignoring: !entering,
        child: FractionalTranslation(
          translation: Offset(dx, 0),
          child: Opacity(opacity: t.clamp(0.0, 1.0), child: page),
        ),
      );
    },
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
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 380),
      reverseDuration: const Duration(milliseconds: 210),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween(begin: .92, end: 1.0).animate(animation),
          child: child,
        ),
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
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      duration: motionDuration,
      curve: Curves.easeOutBack,
      tween: Tween(end: selected ? 1.0 : 0.0),
      builder: (_, t, icon) => Transform.translate(
        offset: Offset(0, -1.4 * t),
        child: Transform.scale(scale: 1 + .12 * t, child: icon),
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
    final reduced = MediaQuery.disableAnimationsOf(context);
    return AnimatedScale(
      scale: reduced || widget.onTap == null
          ? 1
          : _pressed
          ? .956
          : _hover
          ? 1.022
          : 1,
      duration: reduced
          ? Duration.zero
          : Duration(milliseconds: _pressed ? 90 : 260),
      curve: _pressed ? Curves.easeOut : Curves.easeOutCubic,
      child: InkWell(
        onTap: widget.onTap,
        onHighlightChanged: (v) => setState(() => _pressed = v),
        onHover: (v) => setState(() => _hover = v),
        borderRadius: BorderRadius.circular(MusicTheme.cover),
        child: widget.child,
      ),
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
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduced = widget.reduced || MediaQuery.disableAnimationsOf(context);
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
                offset: Offset(34 * _drag.value, 0),
                child: Transform.rotate(
                  angle: _drag.value * .045,
                  child: child,
                ),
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
