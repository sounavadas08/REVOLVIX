import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'music_theme.dart';
import 'glass_optics.dart';
export 'glass_optics.dart' show GlassQuality, GlassScope;

const canvasColor = MusicTheme.canvas;
const textColor = MusicTheme.white;
const mutedColor = MusicTheme.muted;
const accentColor = Color(0xff68dc92);
const cyanColor = Color(0xff93dba7);
const _defaultSecondary = Color(0xff625d75);

ThemeData revolvixTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: const Color(0xff676b75),
        brightness: brightness,
      ).copyWith(
        primary: dark ? accentColor : const Color(0xff19663a),
        secondary: dark ? cyanColor : const Color(0xff376746),
        surface: dark ? canvasColor : const Color(0xfffff7e5),
        onSurface: dark ? textColor : const Color(0xff222123),
        onSurfaceVariant: dark ? mutedColor : const Color(0xff605c56),
        surfaceContainerHigh: dark ? MusicTheme.card : const Color(0xfff0e8d4),
      );
  final baseText =
      (dark ? Typography.material2021().white : Typography.material2021().black)
          .apply(
            fontFamily: 'Roboto',
            bodyColor: scheme.onSurface,
            displayColor: scheme.onSurface,
          );
  return ThemeData(
    fontFamily: 'Roboto',
    textTheme: baseText,
    primaryTextTheme: baseText,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        ...const PageTransitionsTheme().builders,
        TargetPlatform.android: const FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: const FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: const FadeForwardsPageTransitionsBuilder(),
      },
    ),
  );
}

Future<void> showGlassSheet({
  required BuildContext context,
  required WidgetBuilder builder,
  bool useSafeArea = true,
  bool isScrollControlled = false,
  bool centered = false,
  bool reduced = false,
  bool effects = true,
}) {
  final animate = !reduced && !MediaQuery.disableAnimationsOf(context);
  Widget panel(BuildContext context) =>
      GlassSheet(effects: effects, child: builder(context));
  if (centered) {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black54,
      transitionDuration: animate ? MusicTheme.motion : Duration.zero,
      pageBuilder: (context, _, _) => SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: panel(context),
            ),
          ),
        ),
      ),
      transitionBuilder: (context, animation, _, child) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, .12),
            end: Offset.zero,
          ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation),
          child: child,
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: useSafeArea,
    isScrollControlled: isScrollControlled,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black54,
    sheetAnimationStyle: animate
        ? const AnimationStyle(
            duration: MusicTheme.motion,
            reverseDuration: Duration(milliseconds: 220),
          )
        : AnimationStyle.noAnimation,
    builder: panel,
  );
}

class GlassSheet extends StatelessWidget {
  const GlassSheet({super.key, required this.child, this.effects = true});

  final Widget child;
  final bool effects;

  @override
  Widget build(BuildContext context) => LiquidGlassContainer(
    effects: effects,
    radius: MusicTheme.panel,
    blurSigma: 28,
    strength: .48,
    child: Material(type: MaterialType.transparency, child: child),
  );
}

typedef ArtworkPalette = ({Color primary, Color secondary});

class LiquidGlassContainer extends StatelessWidget {
  const LiquidGlassContainer({
    super.key,
    required this.child,
    this.radius = 24,
    this.padding = EdgeInsets.zero,
    this.effects = true,
    this.tint = accentColor,
    this.blurSigma = 18,
    this.strength = 0,
    this.frosted = true,
    this.opticalRim = false,
    this.artworkPath,
    this.artworkUrl,
    this.borderColor,
    this.surfaceColors,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final bool effects;
  final Color tint;
  final double blurSigma;
  final double strength;
  final bool frosted;
  final bool opticalRim;
  final String? artworkPath;
  final String? artworkUrl;
  final Color? borderColor;
  final List<Color>? surfaceColors;

  @override
  Widget build(BuildContext context) {
    final scope = GlassScope.of(context);
    final enabled =
        effects &&
        (scope?.enabled ?? true) &&
        !MediaQuery.highContrastOf(context);
    final quality = scope?.quality ?? GlassQuality.balanced;
    if (frosted &&
        enabled &&
        quality != GlassQuality.performance &&
        (artworkPath != null || artworkUrl != null)) {
      final cached = _cachedArtworkPalette(artworkPath, artworkUrl);
      if (cached != null) {
        return _surface(context, quality, enabled, cached.primary);
      }
      return FutureBuilder<ArtworkPalette>(
        future: _artworkPalette(artworkPath, artworkUrl),
        builder: (context, snapshot) =>
            _surface(context, quality, enabled, snapshot.data?.primary),
      );
    }
    return _surface(context, quality, enabled, null);
  }

  Widget _surface(
    BuildContext context,
    GlassQuality quality,
    bool enabled,
    Color? artwork,
  ) {
    final corners = BorderRadius.circular(radius);
    final light = Theme.of(context).brightness == Brightness.light;
    final performance = quality == GlassQuality.performance;
    final applyBlur = enabled && frosted && !performance;
    final clear = applyBlur && (strength > 0 || opticalRim);
    final shade = artwork ?? tint;
    final colors = !enabled || performance
        ? (light
              ? const [Color(0xfffffaea), Color(0xffeee6cf)]
              : const [Color(0xff24252b), Color(0xff18191e)])
        : surfaceColors ??
              (!frosted
                  ? (light
                        ? const [Color(0xfff6eed9), Color(0xffeae1c9)]
                        : const [Color(0xff1e2027), Color(0xff13151b)])
                  : clear
                  ? [
                      Color.alphaBlend(
                        shade.withValues(alpha: artwork == null ? .025 : .22),
                        light
                            ? const Color(0xaafffff8)
                            : const Color(0x68424a56),
                      ),
                      light ? const Color(0x90fff7e7) : const Color(0x58151923),
                      Color.alphaBlend(
                        shade.withValues(alpha: artwork == null ? .018 : .12),
                        light
                            ? const Color(0xaffffcf2)
                            : const Color(0x84131a26),
                      ),
                    ]
                  : light
                  ? const [Color(0xbafffaea), Color(0xbdeee6cf)]
                  : const [Color(0x99434550), Color(0xaa1b1e27)]);
    final rimStrength = strength > 0 ? strength : .65;
    final surface = CustomPaint(
      foregroundPainter: clear
          ? GlassRim(
              radius,
              light,
              quality == GlassQuality.ultra,
              .62 + .38 * rimStrength,
            )
          : null,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: corners,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: colors,
          ),
          border: Border.all(
            color:
                borderColor ??
                (!frosted || performance
                    ? (light
                          ? const Color(0x18000000)
                          : const Color(0x1cffffff))
                    : clear
                    ? const Color(0x16ffffff)
                    : const Color(0x34ffffff)),
            width: .9,
          ),
        ),
        child: Padding(padding: padding, child: child),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: corners,
        boxShadow: applyBlur
            ? const [
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 12,
                  offset: Offset(0, 5),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: corners,
        child: applyBlur
            ? GlassBackdrop(
                radius: radius,
                strength: strength,
                blur: blurSigma,
                child: surface,
              )
            : surface,
      ),
    );
  }
}

class LiquidGlassButton extends StatelessWidget {
  const LiquidGlassButton({
    super.key,
    required this.onPressed,
    required this.icon,
    this.tooltip,
    this.size = 44,
    this.effects = true,
    this.active = false,
    this.liveBlur = true,
    this.refract = false,
    this.tint = accentColor,
    this.padding = EdgeInsets.zero,
  });

  final VoidCallback? onPressed;
  final Widget icon;
  final String? tooltip;
  final double size;
  final bool effects;
  final bool active;
  final bool liveBlur;
  final bool refract;
  final Color tint;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final light = Theme.of(context).brightness == Brightness.light;
    final quality = GlassScope.qualityOf(context);
    final surfaceColors = light
        ? [
            Color.alphaBlend(
              Theme.of(context).colorScheme.primary
                  .withValues(alpha: active ? .19 : .06),
              const Color(0xd8ffffff),
            ),
            const Color(0xc8f0f2f6),
          ]
        : active
        ? [
            Color.alphaBlend(
              tint.withValues(alpha: .28),
              const Color(0x6630343e),
            ),
            const Color(0x551b1e26),
          ]
        : const [Color(0x32ffffff), Color(0x16ffffff)];

    final ultra = quality == GlassQuality.ultra;
    final performance = quality == GlassQuality.performance;
    final useRim = effects && !performance;
    final useFrost = effects && liveBlur && !performance;
    final button = useFrost
        ? LiquidGlassContainer(
            radius: size / 2,
            // Avoid spawning 7+ simultaneous fragment shaders across circular buttons;
            // callers over sharp photos may opt into `refract: true` for hero controls.
            strength: ultra && refract ? .55 : 0,
            opticalRim: true,
            effects: effects,
            blurSigma: 12,
            tint: tint,
            borderColor: active
                ? tint.withValues(alpha: .55)
                : (light ? const Color(0x88ffffff) : const Color(0x30ffffff)),
            surfaceColors: effects ? surfaceColors : null,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: onPressed,
                customBorder: const CircleBorder(),
                child: SizedBox.square(
                  dimension: size,
                  child: Padding(
                    padding: padding,
                    child: Center(child: icon),
                  ),
                ),
              ),
            ),
          )
        : DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: useRim
                  ? const [
                      BoxShadow(
                        color: Color(0x2e000000),
                        blurRadius: 10,
                        offset: Offset(0, 4),
                      ),
                    ]
                  : null,
            ),
            child: CustomPaint(
              foregroundPainter: useRim
                  ? GlassRim(size / 2, light, ultra, .78)
                  : null,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: effects && !performance
                        ? surfaceColors
                        : (light
                              ? const [Color(0xfff6eed9), Color(0xffeae1c9)]
                              : const [Color(0xff262830), Color(0xff1b1d23)]),
                  ),
                  border: Border.all(
                    color: active
                        ? tint.withValues(alpha: .55)
                        : (light
                              ? const Color(0x24000000)
                              : const Color(0x24ffffff)),
                    width: .85,
                  ),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    onTap: onPressed,
                    customBorder: const CircleBorder(),
                    child: SizedBox.square(
                      dimension: size,
                      child: Padding(
                        padding: padding,
                        child: Center(child: icon),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );

    final wrapped = tooltip == null
        ? button
        : Tooltip(message: tooltip!, child: button);
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: tooltip,
      child: wrapped,
    );
  }
}

class AmbientArtworkBackground extends StatefulWidget {
  const AmbientArtworkBackground({
    super.key,
    this.program,
    this.artworkPath,
    this.artworkUrl,
    required this.effects,
    required this.reduceMotion,
    this.immersive = false,
  });

  final ui.FragmentProgram? program;
  final String? artworkPath;
  final String? artworkUrl;
  final bool effects;
  final bool reduceMotion;
  final bool immersive;

  @override
  State<AmbientArtworkBackground> createState() =>
      _AmbientArtworkBackgroundState();
}

class _AmbientArtworkBackgroundState extends State<AmbientArtworkBackground>
    with SingleTickerProviderStateMixin {
  ui.FragmentShader? _shader;
  ArtworkPalette _palette = (
    primary: const Color(0xff8893a9),
    secondary: _defaultSecondary,
  );
  ArtworkPalette _fromPalette = (
    primary: const Color(0xff8893a9),
    secondary: _defaultSecondary,
  );
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 38),
  );
  DateTime _transitionStart = DateTime.now();
  bool _transitionDone = true;

  @override
  void initState() {
    super.initState();
    _initShader();
    _updateMotion();
    _readArtwork();
  }

  void _initShader() {
    _shader?.dispose();
    try {
      _shader = widget.program?.fragmentShader();
    } on Object {
      _shader = null;
    }
  }

  GlassQuality _quality = GlassQuality.balanced;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = GlassScope.qualityOf(context);
    final still =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.highContrastOf(context);
    if (_quality != next || _accessibilityStatic != still) {
      _accessibilityStatic = still;
      _quality = next;
      _updateMotion();
    }
  }

  @override
  void didUpdateWidget(covariant AmbientArtworkBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.program != widget.program) {
      _initShader();
    }
    _updateMotion();
    if (oldWidget.artworkPath != widget.artworkPath ||
        oldWidget.artworkUrl != widget.artworkUrl) {
      _readArtwork();
    }
  }

  bool get _hasArtwork =>
      widget.artworkPath != null || widget.artworkUrl != null;

  bool _accessibilityStatic = false;

  bool get _drift =>
      Platform.isWindows &&
      _hasArtwork &&
      widget.effects &&
      !_accessibilityStatic &&
      !widget.reduceMotion &&
      _quality != GlassQuality.performance;

  void _updateMotion() {
    final animate =
        _drift ||
        (!_accessibilityStatic &&
            widget.effects &&
            !widget.reduceMotion &&
            _quality == GlassQuality.ultra &&
            _shader != null &&
            !_hasArtwork);
    if (animate && !_motion.isAnimating) _motion.repeat();
    if (!animate && _motion.isAnimating) _motion.stop();
  }

  Future<void> _readArtwork() async {
    final path = widget.artworkPath;
    final url = widget.artworkUrl;
    final cached = _cachedArtworkPalette(path, url);
    if (cached != null) {
      _applyPalette(cached);
      return;
    }
    final palette = await _artworkPalette(path, url);
    if (mounted && path == widget.artworkPath && url == widget.artworkUrl) {
      _applyPalette(palette);
    }
  }

  void _applyPalette(ArtworkPalette next) {
    if (_palette == next) return;
    setState(() {
      _fromPalette = _palette;
      _palette = next;
      _transitionStart = DateTime.now();
      _transitionDone = widget.reduceMotion;
    });
  }

  // Move an already painted, low-resolution wash. Keep the expensive blur
  // below a repaint boundary so it is not recalculated for each animation tick.
  Widget _movingWash(Widget child) {
    if (!_drift) return child;
    return AnimatedBuilder(
      animation: _motion,
      child: RepaintBoundary(child: child),
      builder: (_, wash) {
        final phase = _motion.value * 2 * math.pi;
        return FractionalTranslation(
          translation: Offset(.09 * math.sin(phase), .08 * math.cos(phase)),
          child: Transform.scale(
            scale: 1.28 + .06 * math.sin(phase),
            child: wash,
          ),
        );
      },
    );
  }

  ArtworkPalette _currentPalette() {
    if (widget.reduceMotion || _transitionDone) return _palette;
    final elapsed = DateTime.now().difference(_transitionStart).inMilliseconds;
    final t = (elapsed / 420.0).clamp(0.0, 1.0);
    if (t >= 1.0) {
      _transitionDone = true;
      return _palette;
    }
    return (
      primary: Color.lerp(_fromPalette.primary, _palette.primary, t)!,
      secondary: Color.lerp(_fromPalette.secondary, _palette.secondary, t)!,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (Platform.isWindows &&
        (!widget.effects || MediaQuery.highContrastOf(context))) {
      return ColoredBox(color: Theme.of(context).colorScheme.surface);
    }
    final light = Theme.of(context).brightness == Brightness.light;
    final quality = GlassScope.qualityOf(context);
    final path = widget.artworkPath;
    final url = widget.artworkUrl;
    if (widget.effects &&
        quality != GlassQuality.performance &&
        (path != null || url != null)) {
      final ultra = quality == GlassQuality.ultra;
      final base = light
          ? const Color(0xfff3ead5)
          : widget.immersive
          ? const Color(0xff090c14)
          : canvasColor;
      final blurSigma = ultra ? 38.0 : 28.0;
      final cacheWidth = ultra ? 96 : 64;
      return RepaintBoundary(
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: base),
            ClipRect(
              child: _movingWash(
                ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(
                    sigmaX: blurSigma,
                    sigmaY: blurSigma,
                    tileMode: TileMode.clamp,
                  ),
                  child: path != null
                      ? Image.file(
                          File(path),
                          fit: BoxFit.cover,
                          cacheWidth: cacheWidth,
                          gaplessPlayback: true,
                          filterQuality: FilterQuality.low,
                          errorBuilder: (_, _, _) => const SizedBox(),
                        )
                      : Image.network(
                          url!,
                          fit: BoxFit.cover,
                          cacheWidth: cacheWidth,
                          gaplessPlayback: true,
                          filterQuality: FilterQuality.low,
                          errorBuilder: (_, _, _) => const SizedBox(),
                        ),
                ),
              ),
            ),
            ColoredBox(
              color: (light
                      ? Theme.of(context).colorScheme.surface
                      : const Color(0xff080507))
                  .withValues(
                alpha: light
                    ? .74
                    : widget.immersive
                    ? .36
                    : .54,
              ),
            ),
          ],
        ),
      );
    }
    return _ambient(context, quality);
  }

  Widget _ambient(BuildContext context, GlassQuality quality) {
    if (Theme.of(context).brightness == Brightness.light) {
      return const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xffeae6e0), Color(0xfffff7e5), Color(0xfff3ead5)],
          ),
        ),
      );
    }
    final shader = widget.effects && quality == GlassQuality.ultra
        ? _shader
        : null;
    if (shader != null) {
      return RepaintBoundary(
        child: CustomPaint(
          painter: _AmbientPainter(
            shader: shader,
            paletteSnapshot: _palette,
            paletteProvider: _currentPalette,
            motion: _motion,
            immersive: widget.immersive,
          ),
        ),
      );
    }
    final active = _palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: widget.immersive
              ? [
                  Color.alphaBlend(
                    active.primary.withValues(alpha: .42),
                    const Color(0xff0b0e16),
                  ),
                  Color.alphaBlend(
                    active.secondary.withValues(alpha: .28),
                    const Color(0xff090c14),
                  ),
                  const Color(0xff06080e),
                ]
              : [
                  Color.alphaBlend(
                    active.primary.withValues(alpha: .12),
                    canvasColor,
                  ),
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

// Share in-flight artwork reads and resolved palettes between dock and background.
final _palettes = <(String?, String?), Future<ArtworkPalette>>{};
final _paletteCache = <(String?, String?), ArtworkPalette>{};

ArtworkPalette? _cachedArtworkPalette(String? path, String? url) {
  final key = (path, path == null ? url : null);
  return _paletteCache[key];
}

Future<ArtworkPalette> _artworkPalette(String? path, String? url) {
  final key = (path, path == null ? url : null);
  final existing = _palettes[key];
  if (existing != null) return existing;
  if (_palettes.length >= 32) {
    final oldest = _palettes.keys.first;
    _palettes.remove(oldest);
    _paletteCache.remove(oldest);
  }
  final future = _sampleArtwork(path: path, url: url).then((palette) {
    _paletteCache[key] = palette;
    return palette;
  });
  _palettes[key] = future;
  return future;
}

Future<ArtworkPalette> _sampleArtwork({String? path, String? url}) async {
  try {
    Uint8List? bytes;
    if (path != null) {
      final file = File(path);
      if (await file.exists()) {
        bytes = await file.readAsBytes();
      }
    } else if (url != null) {
      final uri = Uri.tryParse(url);
      if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 4);
        try {
          final req = await client.getUrl(uri);
          final res = await req.close().timeout(const Duration(seconds: 5));
          if (res.statusCode == HttpStatus.ok) {
            final chunks = <int>[];
            await for (final chunk in res) {
              chunks.addAll(chunk);
              if (chunks.length > 2 * 1024 * 1024) break;
            }
            bytes = Uint8List.fromList(chunks);
          }
        } finally {
          client.close();
        }
      }
    }
    if (bytes == null || bytes.isEmpty) {
      return (primary: const Color(0xff8893a9), secondary: _defaultSecondary);
    }
    return await extractPaletteFromBytes(bytes);
  } on Object {
    return (primary: const Color(0xff8893a9), secondary: _defaultSecondary);
  }
}

Future<ArtworkPalette> extractPaletteFromBytes(Uint8List bytes) async {
  try {
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 24,
      targetHeight: 24,
    );
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        final rgba = await image.toByteData();
        if (rgba == null) {
          return (
            primary: const Color(0xff8893a9),
            secondary: _defaultSecondary,
          );
        }
        double rTop = 0, gTop = 0, bTop = 0, wTop = 0;
        double rBot = 0, gBot = 0, bBot = 0, wBot = 0;
        final pixelCount = rgba.lengthInBytes ~/ 4;
        final split = pixelCount ~/ 2;
        for (var p = 0; p < pixelCount; p++) {
          final i = p * 4;
          final r = rgba.getUint8(i);
          final g = rgba.getUint8(i + 1);
          final b = rgba.getUint8(i + 2);
          final a = rgba.getUint8(i + 3);
          final chroma =
              math.max(r, math.max(g, b)) - math.min(r, math.min(g, b));
          final weight = ((chroma + 24) / 279) * a;
          if (p < split) {
            rTop += r * weight;
            gTop += g * weight;
            bTop += b * weight;
            wTop += weight;
          } else {
            rBot += r * weight;
            gBot += g * weight;
            bBot += b * weight;
            wBot += weight;
          }
        }
        if (wTop + wBot < 1) {
          return (
            primary: const Color(0xff8893a9),
            secondary: _defaultSecondary,
          );
        }
        final primaryRaw = wTop >= 1
            ? Color.fromARGB(
                255,
                (rTop / wTop).round(),
                (gTop / wTop).round(),
                (bTop / wTop).round(),
              )
            : Color.fromARGB(
                255,
                (rBot / wBot).round(),
                (gBot / wBot).round(),
                (bBot / wBot).round(),
              );
        final secondaryRaw = wBot >= 1
            ? Color.fromARGB(
                255,
                (rBot / wBot).round(),
                (gBot / wBot).round(),
                (bBot / wBot).round(),
              )
            : primaryRaw;

        return (
          primary: _normalizeMoodColor(
            primaryRaw,
            minLight: 0.24,
            maxLight: 0.50,
          ),
          secondary: _normalizeMoodColor(
            secondaryRaw,
            minLight: 0.14,
            maxLight: 0.34,
          ),
        );
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  } on Object {
    return (primary: const Color(0xff8893a9), secondary: _defaultSecondary);
  }
}

Color _normalizeMoodColor(
  Color color, {
  required double minLight,
  required double maxLight,
}) {
  final hsl = HSLColor.fromColor(color);
  final sat = hsl.saturation < 0.18
      ? hsl.saturation
      : hsl.saturation.clamp(0.35, 0.85);
  final light = hsl.lightness.clamp(minLight, maxLight);
  return hsl.withSaturation(sat).withLightness(light).toColor();
}

class _AmbientPainter extends CustomPainter {
  _AmbientPainter({
    required this.shader,
    required this.paletteSnapshot,
    required this.paletteProvider,
    required this.motion,
    required this.immersive,
  }) : super(repaint: motion);

  final ui.FragmentShader shader;
  final ArtworkPalette paletteSnapshot;
  final ArtworkPalette Function() paletteProvider;
  final Animation<double> motion;
  final bool immersive;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final palette = paletteProvider();
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, palette.primary.r)
      ..setFloat(3, palette.primary.g)
      ..setFloat(4, palette.primary.b)
      ..setFloat(5, motion.value * math.pi * 2)
      ..setFloat(6, palette.secondary.r)
      ..setFloat(7, palette.secondary.g)
      ..setFloat(8, palette.secondary.b)
      ..setFloat(9, immersive ? 1.0 : 0.0);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _AmbientPainter oldDelegate) =>
      oldDelegate.shader != shader ||
      oldDelegate.paletteSnapshot != paletteSnapshot ||
      oldDelegate.motion != motion ||
      oldDelegate.immersive != immersive;
}

const revolvixMarkAsset = 'assets/branding/revolvix_mark.png';

class RevolvixMark extends StatelessWidget {
  const RevolvixMark({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) {
    final cacheWidth = (size * MediaQuery.devicePixelRatioOf(context))
        .ceil()
        .clamp(1, 512);
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * .2),
      child: Image.asset(
        revolvixMarkAsset,
        width: size,
        height: size,
        cacheWidth: cacheWidth,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.low,
        excludeFromSemantics: true,
        errorBuilder: (context, error, stackTrace) =>
            Icon(Icons.public_rounded, size: size),
      ),
    );
  }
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
          colors: [Color(0xff343640), Color(0xff20212a)],
        ),
      ),
      child: Center(child: RevolvixMark(size: size * .55)),
    );
    final cacheWidth = (size * MediaQuery.devicePixelRatioOf(context))
        .ceil()
        .clamp(1, 1024);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: path != null
            ? Image.file(
                File(path!),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                filterQuality: FilterQuality.low,
                excludeFromSemantics: true,
                cacheWidth: cacheWidth,
                errorBuilder: (_, _, _) => url == null
                    ? fallback
                    : Image.network(
                        url!,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.low,
                        excludeFromSemantics: true,
                        cacheWidth: cacheWidth,
                        errorBuilder: (_, _, _) => fallback,
                      ),
              )
            : url != null
            ? Image.network(
                url!,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                filterQuality: FilterQuality.low,
                excludeFromSemantics: true,
                cacheWidth: cacheWidth,
                errorBuilder: (_, _, _) => fallback,
              )
            : fallback,
      ),
    );
  }
}
