/// Aurora background (液态玻璃 B — the canvas the glass refracts).
///
/// A faithful port of `core.js drawAurora`: base fill → ten anchored radial
/// blobs cycling the palette's four hues → five diagonal liquid bands → top
/// soft light → (dark) vignette → grain. Rendered once per
/// (size, preset, brightness) into a cached `ui.Image`; the cached image is
/// what the refraction shader samples, and the breathing pulse is a cheap
/// canvas transform of that texture (AA-4), not a re-render.
///
/// Glass surfaces register their rim geometry with [AuroraScope]; the
/// background paints a displacement-warped copy of the aurora under each rim
/// band (the browser's feDisplacementMap stage), which the glass' own
/// backdrop blur then softens — real content is never bent (non-goal, and
/// why scroll fades exist).
library;

import 'dart:async';
import 'dart:io' show File, Platform;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:qcopy_app/core/glass/glass_preset.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Whether the aurora breathing loop runs. Tests park it (an always-
/// repeating ticker breaks pumpAndSettle across the whole suite);
/// production keeps the AA-4 breathing alive. Detected without importing
/// flutter_test: the automated binding announces itself by type name
/// (this Flutter fork does not export FLUTTER_TEST into the environment).
bool get auroraBreathingEnabled {
  if (Platform.environment.containsKey('FLUTTER_TEST')) return false;
  final binding = WidgetsBinding.instance;
  return !binding.runtimeType.toString().contains('TestWidgetsFlutterBinding');
}

/// Deterministic PRNG — the exact mulberry32 from core.js, so the rendered
/// aurora matches the preview frame-for-frame for a given seed.
///
/// The JS original relies on `Math.imul` and `>>> 0` wrapping every
/// intermediate back to 32 bits; Dart ints are 64-bit, so each product is
/// masked explicitly — an unmasked product overflows into ~1e11 territory
/// and the "random in [0,1)" values come out astronomically large (which
/// painted the whole canvas off-screen and blacked the aurora out).
class AuroraRandom {
  /// Seeds from [seed].
  AuroraRandom(int seed) : _a = seed & 0xFFFFFFFF;

  int _a;

  /// (a * b) mod 2^32 — the Dart equivalent of JS `Math.imul(a, b)`.
  static int _imul32(int a, int b) {
    final al = a & 0xFFFF;
    final ah = (a >>> 16) & 0xFFFF;
    final low = (al * b) & 0xFFFFFFFF;
    final high = ((ah * b) & 0xFFFF) << 16;
    return (low + high) & 0xFFFFFFFF;
  }

  /// Next uniform double in [0, 1).
  double next() {
    _a = (_a + 0x6D2B79F5) & 0xFFFFFFFF;
    var t = _a;
    t = _imul32(t ^ (t >>> 15), t | 1);
    t ^= (t + _imul32(t ^ (t >>> 7), t | 61)) & 0xFFFFFFFF;
    return ((t ^ (t >>> 14)) & 0xFFFFFFFF) / 4294967296;
  }
}

/// One registered glass rim the aurora warps itself under.
class AuroraRimHandle {
  AuroraRimHandle._(this._notifier);

  final _AuroraRims _notifier;

  /// Rect in aurora/root coordinates; null = not on screen.
  Rect? rect;

  /// The glass corner radius.
  double radius = 0;

  /// Refraction tier (depth / band / pow).
  GlassRefractionTier tier = QCopyGlassRefraction.panel;

  /// Remove this rim from the warp pass.
  void dispose() => _notifier.remove(this);
}

class _AuroraRims extends ChangeNotifier {
  final List<AuroraRimHandle> _handles = [];

  AuroraRimHandle register() {
    final handle = AuroraRimHandle._(this);
    _handles.add(handle);
    return handle;
  }

  void remove(AuroraRimHandle handle) {
    _handles.remove(handle);
    notifyListeners();
  }

  void changed() => notifyListeners();

  Iterable<AuroraRimHandle> get handles => _handles;
}

/// Inherited scope exposing the cached aurora image + rim registry so glass
/// surfaces can warp the background under their rims.
class AuroraScope extends InheritedWidget {
  /// Constructs the scope (built by [AuroraBackground]).
  const AuroraScope({
    required this.image,
    required this.rims,
    required this.rootBoxOf,
    required super.child,
    super.key,
  });

  /// The cached aurora image (null until the first async render lands).
  final ui.Image? image;

  /// Rim registry (glass surfaces subscribe to this).
  final _AuroraRims rims;

  /// Resolves the aurora's root render box (for global-rect measurement).
  final RenderBox? Function() rootBoxOf;

  @override
  bool updateShouldNotify(AuroraScope oldWidget) => oldWidget.image != image;

  /// The scope, or null outside the aurora (tests / headless).
  static AuroraScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AuroraScope>();
}

/// Mixin for glass surfaces: keeps a rim handle in sync with the widget's
/// on-screen rect. Call [syncRim] from a post-frame callback each build; the
/// global rect is measured against the aurora's root coordinate space.
mixin GlassRimSync<T extends StatefulWidget> on State<T> {
  AuroraRimHandle? _rimHandle;

  /// The refraction tier this surface uses.
  GlassRefractionTier get rimTier => QCopyGlassRefraction.panel;

  /// Corner radius to warp with (match the glass clip radius).
  double get rimRadius => 0;

  /// Whether the rim should be registered at all.
  bool get rimEnabled => true;

  /// Measures this State's widget and updates the aurora rim.
  void syncRim() {
    final scope = AuroraScope.maybeOf(context);
    if (!mounted || !rimEnabled || scope == null) {
      _rimHandle?.dispose();
      _rimHandle = null;
      return;
    }
    final box = context.findRenderObject() as RenderBox?;
    final rootBox = scope.rootBoxOf();
    if (box == null ||
        rootBox == null ||
        !box.attached ||
        !box.hasSize ||
        !rootBox.hasSize) {
      return;
    }
    final global = box.localToGlobal(Offset.zero, ancestor: rootBox);
    _rimHandle ??= scope.rims.register();
    final rect = global & box.size;
    final changed = _rimHandle!.rect != rect || _rimHandle!.radius != rimRadius;
    _rimHandle!
      ..rect = rect
      ..radius = rimRadius
      ..tier = rimTier;
    if (changed) scope.rims.changed();
  }

  @override
  void dispose() {
    _rimHandle?.dispose();
    _rimHandle = null;
    super.dispose();
  }
}

/// The aurora background widget. Fills its parent (mount it window-root).
class AuroraBackground extends StatefulWidget {
  /// Constructs the background.
  const AuroraBackground({
    required this.preset,
    required this.brightness,
    super.key,
  });

  /// Which aurora preset.
  final GlassPreset preset;

  /// Light / dark variant.
  final Brightness brightness;

  @override
  State<AuroraBackground> createState() => _AuroraBackgroundState();
}

class _AuroraBackgroundState extends State<AuroraBackground>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// Phase of the 20s breathing cycle. It never ticks on its own — it is
  /// only a value holder that notifies the painter — the periodic timer
  /// below pushes it forward.
  late final AnimationController _breath;

  /// The breathing clock (2026-12-19 真机实测). The cycle moves a fraction
  /// of a pixel per frame, so it is sampled at
  /// [QCopyGlassMotion.auroraBreathHz] with a TIMER, not a Ticker: a ticker
  /// asks for a frame on every vsync, so the first cut of this change still
  /// rendered the idle shell at 120fps (measured: 248 frames in 2s, 6ms of
  /// raster each) while only repainting 30×/s. A timer only assigns the
  /// phase; that notifies the painter, which schedules exactly one frame
  /// per sample — the idle shell now draws 30 frames/s, and none at all
  /// in the background (AA-4 kept: the motion itself is indistinguishable
  /// from the per-frame one).
  Timer? _breathTimer;

  /// Wall time of the current cycle; survives a background pause so the
  /// aurora does not jump when the app comes back.
  final Stopwatch _breathClock = Stopwatch();

  /// Whether the loop is allowed right now (a painted aurora, motion on)
  /// and whether the app is in the foreground.
  bool _breathAllowed = false;
  bool _foreground = true;

  ui.Image? _image;
  _AuroraCacheKey? _cachedFor;
  final _AuroraRims _rims = _AuroraRims();
  ui.FragmentProgram? _refractionProgram;

  static final Future<ui.FragmentProgram> _programLoader =
      ui.FragmentProgram.fromAsset('assets/shaders/glass_refraction.frag');

  static final Duration _breathStep = Duration(
    microseconds:
        Duration.microsecondsPerSecond ~/ QCopyGlassMotion.auroraBreathHz,
  );

  @override
  void initState() {
    super.initState();
    _breath = AnimationController(
      vsync: this,
      duration: QCopyGlassMotion.auroraBreath,
    );
    WidgetsBinding.instance.addObserver(this);
    unawaited(_programLoader.then((program) {
      if (mounted) setState(() => _refractionProgram = program);
    }).catchError((Object _) {
      // Shader unavailable — refraction degrades to no-op (AA-3 fallback).
    }));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _breathTimer?.cancel();
    _breath.dispose();
    _image?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Backgrounded: stop producing frames entirely (a timer alone is
    // cheap, but each fire would still schedule a paint).
    _foreground = state == AppLifecycleState.resumed;
    _syncBreath();
  }

  void _onBreathTimer() {
    if (!mounted) return;
    // Wall time drives the phase, so the cycle keeps its length whatever
    // the sample rate or the display's refresh rate.
    _breath.value = (_breathClock.elapsedMicroseconds /
            QCopyGlassMotion.auroraBreath.inMicroseconds) %
        1.0;
  }

  /// The loop runs ONLY over a painted aurora, in the foreground, and never
  /// under tests (a repeating timer breaks pumpAndSettle across the whole
  /// suite) or reduced-motion — [auroraBreathingEnabled] detects the test
  /// binding.
  void _syncBreath() {
    final shouldRun = _breathAllowed && _foreground;
    if (shouldRun && _breathTimer == null) {
      if (!_breathClock.isRunning) _breathClock.start();
      _breathTimer = Timer.periodic(_breathStep, (_) => _onBreathTimer());
      _onBreathTimer();
    } else if (!shouldRun && _breathTimer != null) {
      _breathTimer?.cancel();
      _breathTimer = null;
      if (!_breathAllowed) {
        // No breathing at all (solid / reduced motion): back to the
        // unscaled picture.
        _breathClock
          ..stop()
          ..reset();
        _breath.value = 0;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final size = Size(media.size.width, media.size.height);
    final reducedMotion = media.disableAnimations || !auroraBreathingEnabled;

    // 纯色 mode (2026-12-17 用户追加): the `solid` preset — and dark mode
    // altogether — skip the aurora picture; the painter draws a plain base
    // fill instead. Dark reads calmer without the pastel blobs.
    final solidMode = widget.preset == GlassPreset.solid ||
        widget.brightness == Brightness.dark;
    _breathAllowed = !reducedMotion && !solidMode;
    _syncBreath();

    final key = _AuroraCacheKey(
      width: size.width,
      height: size.height,
      preset: widget.preset,
      brightness: widget.brightness,
    );
    if (!solidMode && _cachedFor != key) {
      _cachedFor = key;
      unawaited(_renderImage(size));
    }

    return AuroraScope(
      image: _image,
      rims: _rims,
      rootBoxOf: () {
        final box = context.findRenderObject();
        return box is RenderBox && box.hasSize ? box : null;
      },
      child: ClipRect(
        // No AnimatedBuilder: rim registrations and the breathing phase
        // repaint the painter DIRECTLY (`repaint:`), so a breath sample
        // costs one paint — never a widget rebuild of the whole background.
        child: CustomPaint(
          size: Size.infinite,
          painter: _AuroraPainter(
            image: _image,
            rims: _rims,
            breath: _breath,
            program: _refractionProgram,
            reducedMotion: reducedMotion,
            solidMode: solidMode,
            solidBase: widget.brightness == Brightness.dark
                ? QCopyAuroraPalettes.solidBaseDark
                : QCopyAuroraPalettes.solidBaseLight,
            repaint: Listenable.merge([_rims, _breath]),
          ),
        ),
      ),
    );
  }

  Future<void> _renderImage(Size size) async {
    final dpr = math.min(
      MediaQuery.devicePixelRatioOf(context),
      QCopyAuroraGeometry.dprCap,
    );
    final px = Size(
      (size.width * dpr).roundToDouble(),
      (size.height * dpr).roundToDouble(),
    );
    if (px.width < 2 || px.height < 2) return;
    final grain = await buildGrainTile();
    final picture = paintAuroraPicture(
      px,
      widget.preset,
      widget.brightness,
      grain: grain,
    );
    final image = await picture.toImage(
      px.width.round(),
      px.height.round(),
    );
    picture.dispose();
    if (!mounted) {
      image.dispose();
      return;
    }
    setState(() {
      _image?.dispose();
      _image = image;
    });
  }
}

/// Cache key for the aurora image.
class _AuroraCacheKey {
  const _AuroraCacheKey({
    required this.width,
    required this.height,
    required this.preset,
    required this.brightness,
  });

  final double width;
  final double height;
  final GlassPreset preset;
  final Brightness brightness;

  @override
  bool operator ==(Object other) =>
      other is _AuroraCacheKey &&
      other.width == width &&
      other.height == height &&
      other.preset == preset &&
      other.brightness == brightness;

  @override
  int get hashCode => Object.hash(width, height, preset, brightness);
}

/// The aurora painter — cached image + registered warp bands.
/// The kit's `--m-sat:1.7` / `--m-br:1.04` chain (rec709-luminance
/// saturation × linear brightness) as one color matrix. Baked into the
/// aurora's paint — the CSS leg can't ride the glass BackdropFilter on this
/// Flutter fork, and without it the dawn palette read as a grey wash.
final ColorFilter _auroraToneFilter = () {
  final s = QCopyGlassRecipe.saturation;
  final b = QCopyGlassRecipe.brightness;
  const lr = 0.213;
  const lg = 0.715;
  const lb = 0.072;
  return ColorFilter.matrix(<double>[
    b * (lr * (1 - s) + s),
    b * (lg * (1 - s)),
    b * (lb * (1 - s)),
    0,
    0,
    b * (lr * (1 - s)),
    b * (lg * (1 - s) + s),
    b * (lb * (1 - s)),
    0,
    0,
    b * (lr * (1 - s)),
    b * (lg * (1 - s)),
    b * (lb * (1 - s) + s),
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ]);
}();

class _AuroraPainter extends CustomPainter {
  _AuroraPainter({
    required this.image,
    required this.rims,
    required this.breath,
    required this.program,
    required this.reducedMotion,
    required this.solidMode,
    required this.solidBase,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final ui.Image? image;

  /// The live rim registry, read at PAINT time: a glass surface registering
  /// or moving repaints the background without a widget rebuild.
  final _AuroraRims rims;

  /// Phase of the breathing cycle, read at paint time.
  final AnimationController breath;

  final ui.FragmentProgram? program;
  final bool reducedMotion;

  /// 纯色 mode: no aurora at all — one plain base fill (dark mode and the
  /// `solid` preset both land here).
  final bool solidMode;
  final Color solidBase;

  @override
  void paint(Canvas canvas, Size size) {
    if (solidMode) {
      canvas.drawRect(Offset.zero & size, Paint()..color = solidBase);
      return;
    }
    final img = image;
    if (img == null) return;
    // The kit's `backdrop-filter: saturate(1.7) brightness(1.04)` leg is
    // baked into the aurora itself (this Flutter fork has no
    // ImageFilter.colorFilter for the glass BackdropFilter) — without it the
    // pastel dawn read as a grey wash behind the sheet.
    final paint = Paint()..colorFilter = _auroraToneFilter;
    // Overscan so the breathing scale-down never reveals the canvas edge.
    final dest = (Offset.zero & size).inflate(
      size.shortestSide * QCopyAuroraGeometry.breathAmplitude * 2,
    );
    final phase = breath.value;
    if (!reducedMotion && phase != 0) {
      final s = 1 +
          math.sin(phase * math.pi * 2) * QCopyAuroraGeometry.breathAmplitude;
      canvas.save();
      canvas.translate(size.width / 2, size.height / 2);
      canvas.scale(s, s);
      canvas.translate(-size.width / 2, -size.height / 2);
      canvas.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        dest,
        paint,
      );
      canvas.restore();
    } else {
      canvas.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        dest,
        paint,
      );
    }

    // Warp bands: displaced aurora under each registered rim.
    final program = this.program;
    if (program == null) return;
    final canvasRect = Offset.zero & size;
    for (final rim in rims.handles) {
      final rect = rim.rect;
      if (rect == null || !rect.overlaps(canvasRect)) continue;
      final depth = QCopyGlassRefraction.depthFor(
        rim.tier,
        math.min(rect.width, rect.height),
      );
      final shader = program.fragmentShader()
        ..setImageSampler(0, img)
        ..setFloat(0, rect.width)
        ..setFloat(1, rect.height)
        ..setFloat(2, rect.left)
        ..setFloat(3, rect.top)
        ..setFloat(4, size.width)
        ..setFloat(5, size.height)
        ..setFloat(6, rim.radius)
        ..setFloat(7, depth)
        ..setFloat(8, rim.tier.band)
        ..setFloat(9, rim.tier.pow);
      canvas.drawRect(rect, Paint()..shader = shader);
    }
  }

  @override
  bool shouldRepaint(_AuroraPainter oldDelegate) =>
      oldDelegate.image != image ||
      !identical(oldDelegate.breath, breath) ||
      oldDelegate.program != program ||
      oldDelegate.reducedMotion != reducedMotion ||
      oldDelegate.solidMode != solidMode ||
      oldDelegate.solidBase != solidBase ||
      !identical(oldDelegate.rims, rims);
}

/// Draws the aurora into a picture (pure function — testable without a
/// widget tree). [grain] is the pre-rendered noise tile drawn with an
/// overlay blend so the signed luminance jitter lands on the composed
/// aurora the same way core.js' ImageData pass does.
ui.Picture paintAuroraPicture(
  Size px,
  GlassPreset preset,
  Brightness brightness, {
  ui.Image? grain,
}) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, Offset.zero & px);
  final dark = brightness == Brightness.dark;
  final palette = preset.palette();
  final base = palette.base(brightness);
  final blobs = palette.blobs(brightness);
  final vivid = QCopyGlassDimens.auroraVivid;
  final r = AuroraRandom(QCopyGlassDimens.auroraSeedBase);

  final w = px.width;
  final h = px.height;
  final maxSide = math.max(w, h);
  final minSide = math.min(w, h);

  Color alpha(Color c, double a) => c.withValues(alpha: a.clamp(0.0, 1.0));

  // 1) Base.
  canvas.drawRect(Offset.zero & px, Paint()..color = base);

  // 2) Ten anchored blobs.
  for (var i = 0; i < QCopyAuroraGeometry.anchors.length; i++) {
    final anchor = QCopyAuroraGeometry.anchors[i];
    final cx =
        (anchor.$1 + (r.next() - 0.5) * QCopyAuroraGeometry.anchorJitter) * w;
    final cy =
        (anchor.$2 + (r.next() - 0.5) * QCopyAuroraGeometry.anchorJitter) * h;
    final rad = minSide *
            (dark
                ? QCopyAuroraGeometry.blobRadiusDark
                : QCopyAuroraGeometry.blobRadiusLight) +
        r.next() * maxSide * QCopyAuroraGeometry.blobRadiusSpan;
    final col = blobs[i % blobs.length];
    final alphaBase = (dark
            ? QCopyAuroraGeometry.blobAlphaDark
            : QCopyAuroraGeometry.blobAlphaLight) *
        vivid *
        (QCopyAuroraGeometry.blobAlphaJitterBase +
            r.next() * QCopyAuroraGeometry.blobAlphaJitterSpan);
    final g = ui.Gradient.radial(
      Offset(cx, cy),
      rad,
      [
        alpha(col, alphaBase),
        alpha(col, alphaBase * QCopyAuroraGeometry.blobAlphaMidFactor),
        alpha(col, 0),
      ],
      const [0, 0.5, 1],
    );
    canvas.drawRect(
      Rect.fromCircle(center: Offset(cx, cy), radius: rad),
      Paint()..shader = g,
    );
  }

  // 3) Diagonal liquid bands.
  for (var s = 0; s < QCopyAuroraGeometry.bandCount; s++) {
    final cx = (QCopyAuroraGeometry.bandCenterBase +
            r.next() * QCopyAuroraGeometry.bandCenterSpan) *
        w;
    final cy = (QCopyAuroraGeometry.bandCenterBase +
            r.next() * QCopyAuroraGeometry.bandCenterSpan) *
        h;
    final len = (QCopyAuroraGeometry.bandLenBase +
            r.next() * QCopyAuroraGeometry.bandLenSpan) *
        maxSide;
    final th = (QCopyAuroraGeometry.bandThickBase +
            r.next() * QCopyAuroraGeometry.bandThickSpan) *
        maxSide;
    final ang = QCopyAuroraGeometry.bandAngleBase +
        (r.next() - 0.5) * QCopyAuroraGeometry.bandAngleJitter;
    final sc = blobs[(s + 2) % blobs.length];
    final sa = (dark
            ? QCopyAuroraGeometry.bandAlphaDark
            : QCopyAuroraGeometry.bandAlphaLight) *
        vivid;
    canvas.save();
    canvas.translate(cx, cy);
    canvas.rotate(ang);
    canvas.scale(len, th);
    final g = ui.Gradient.radial(
      Offset.zero,
      1,
      [
        alpha(sc, sa),
        alpha(sc, sa * QCopyAuroraGeometry.bandAlphaMidFactor),
        alpha(sc, 0),
      ],
      const [0, 0.7, 1],
    );
    canvas.drawCircle(Offset.zero, 1, Paint()..shader = g);
    canvas.restore();
  }

  // 4) Top soft light.
  final top = ui.Gradient.linear(
    Offset.zero,
    Offset(0, h * 0.5),
    [
      dark ? const Color(0x0DFFFFFF) : const Color(0x80FFFFFF),
      const Color(0x00FFFFFF),
    ],
  );
  canvas.drawRect(
    Rect.fromLTWH(0, 0, w, h * 0.5),
    Paint()..shader = top,
  );

  // 5) Dark vignette.
  if (dark) {
    final vg = ui.Gradient.radial(
      Offset(w / 2, h / 2),
      maxSide * 0.75,
      [
        const Color(0x00000000),
        const Color(0x00000000),
        alpha(const Color(0xFF000000), QCopyAuroraGeometry.vignetteAlpha),
      ],
      [0, QCopyAuroraGeometry.vignetteInner / 0.75, 1],
    );
    canvas.drawRect(Offset.zero & px, Paint()..shader = vg);
  }

  // 6) Grain — overlay-blended noise tile.
  if (grain != null) {
    canvas.saveLayer(
      null,
      Paint()
        ..blendMode = BlendMode.overlay
        ..color = Colors.white.withValues(
          alpha: QCopyAuroraGeometry.grainOverlayAlpha,
        ),
    );
    final tilePaint = Paint()
      ..shader = ui.ImageShader(
        grain,
        TileMode.repeated,
        TileMode.repeated,
        Matrix4.identity().storage,
      );
    canvas.drawRect(Offset.zero & px, tilePaint);
    canvas.restore();
  }

  return recorder.endRecording();
}

/// Builds the grain noise tile (async — ImmutableBuffer decode). The tile's
/// luminance jitters ±[amp]/2 around mid-grey so an overlay blend adds the
/// same signed noise core.js applies per channel.
Future<ui.Image> buildGrainTile() async {
  const side = QCopyAuroraGeometry.grainTileSize;
  final contrast = QCopyAuroraGeometry.grainContrast;
  final bytes = Uint8List(side * side * 4);
  final rng = math.Random(QCopyGlassDimens.auroraSeedBase);
  for (var i = 0; i < side * side; i++) {
    final n = ((rng.nextDouble() - 0.5) * 2 * contrast).round();
    final v = (128 + n).clamp(0, 255);
    bytes[i * 4] = v;
    bytes[i * 4 + 1] = v;
    bytes[i * 4 + 2] = v;
    bytes[i * 4 + 3] = 255;
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final descriptor = ui.ImageDescriptor.raw(
    buffer,
    width: side,
    height: side,
    pixelFormat: ui.PixelFormat.rgba8888,
  );
  final codec = await descriptor.instantiateCodec();
  final frame = await codec.getNextFrame();
  codec.dispose();
  return frame.image;
}
