// Mobile QR scan surface for the pairing guide.
//
// The camera is opened by the MobileScanner widget itself, which is what
// raises the OS permission prompt; the page only observes the outcome through
// [QrScannerController.requestCameraAccess]. A denial must not dead-end the
// wizard, so it lands on a guidance state with retry + manual-entry escape
// instead of an error.
//
// The page only ever produces a parsed [QrPayload] — address policy lives in
// the notifier, and a foreign QR (another app's code) is ignored in place so
// the preview stays live for the real one.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qcopy_app/core/di/debug_log.dart';
import 'package:qcopy_app/core/di/platform_providers.dart' show qrScannerProvider;
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/domain/seams/qr_scanner.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/platform/mobile/qr_scanner_impl.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Opens the scan page. Resolves with the scanned payload, or null when the
/// user backed out.
Future<QrPayload?> showQrScanPage(BuildContext context) =>
    Navigator.of(context).push<QrPayload>(
      MaterialPageRoute<QrPayload>(
        fullscreenDialog: true,
        builder: (_) => const QrScanPage(),
      ),
    );

enum _ScanPhase { requesting, denied, scanning }

/// Fullscreen camera page used by the pairing guide's scan entry.
class QrScanPage extends ConsumerStatefulWidget {
  /// Creates the scan page (reads the host's [QrScannerController]).
  const QrScanPage({super.key});

  @override
  ConsumerState<QrScanPage> createState() => _QrScanPageState();
}

class _QrScanPageState extends ConsumerState<QrScanPage> {
  static const String _tag = 'pairing.qr';

  StreamSubscription<String>? _sub;
  _ScanPhase _phase = _ScanPhase.requesting;
  bool _sawForeignCode = false;

  /// Bumped by the retry action so the preview remounts — the plugin's widget
  /// is what starts the camera, and a denied session only re-prompts on a new
  /// mount.
  int _session = 0;

  /// Captured in [initState]: `dispose` must not touch `ref` (the element is
  /// already defunct there), but it still has to free the camera.
  late final QrScannerController _scanner;

  @override
  void initState() {
    super.initState();
    _scanner = ref.read(qrScannerProvider);
    _watchPermission();
  }

  /// The preview is mounted while this awaits, because the `MobileScanner`
  /// widget is what opens the camera and raises the OS prompt; the phase only
  /// flips to [denied] once the plugin reports `permissionDenied`.
  Future<void> _watchPermission() async {
    final granted = await _scanner.requestCameraAccess();
    if (!mounted) return;
    setState(() => _phase = granted ? _ScanPhase.scanning : _ScanPhase.denied);
    if (granted) {
      _sub ??= _scanner.detections.listen(_onDetection);
    }
  }

  void _retry() {
    setState(() {
      _phase = _ScanPhase.requesting;
      _sawForeignCode = false;
      _session++;
    });
    _watchPermission();
  }

  void _onDetection(String raw) {
    if (_phase != _ScanPhase.scanning || !mounted) return;
    try {
      final payload = QrPayloadParser.parse(raw);
      logPipeline(_tag,
          'scanned code=${payload.pairingId} fp=${payload.fp} ttl=${payload.ttl}');
      // Gate re-entry before popping: mobile_scanner keeps emitting the same
      // code while the route unwinds, and a second pop would remove the page
      // *beneath* this one — the black screen after a successful scan.
      _phase = _ScanPhase.requesting;
      unawaited(_sub?.cancel());
      _sub = null;
      Navigator.of(context).pop(payload);
    } on QrPayloadParseException catch (e) {
      // Some other QR on screen: keep scanning and say so once.
      logPipeline(_tag, 'ignored foreign code: ${e.message}');
      if (!_sawForeignCode) setState(() => _sawForeignCode = true);
    }
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    unawaited(_scanner.stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      backgroundColor: Colors.black,
      // Full-bleed camera with the controls floated over it: a scan surface
      // that shrinks the preview into a box reads as broken, not as a scanner.
      body: _phase == _ScanPhase.denied
          ? _Denied(
              l10n: l10n,
              onRetry: _retry,
              onManual: () => Navigator.of(context).pop(),
            )
          : _Preview(
              key: ValueKey(_session),
              scanner: _scanner,
              title: l10n.qrScanTitle,
              hint: l10n.qrScanHint,
              warning: _sawForeignCode ? l10n.qrScanInvalidHint : null,
              onClose: () => Navigator.of(context).pop(),
            ),
    );
  }
}

/// Fullscreen finder: live preview, a dimmed scrim with a square cutout,
/// corner brackets, and the guidance text inside that square.
class _Preview extends StatelessWidget {
  const _Preview({
    super.key,
    required this.scanner,
    required this.title,
    required this.hint,
    required this.warning,
    required this.onClose,
  });

  final QrScannerController scanner;
  final String title;
  final String hint;
  final String? warning;
  final VoidCallback onClose;

  /// Side of the finder square, as a fraction of the shorter screen edge.
  static const double _finderFraction = 0.66;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final side = math.min(size.width, size.height) * _finderFraction;
    // Slightly above centre so the text under the icon stays inside the box
    // and the thumb has room for the close affordance.
    final window = Rect.fromCenter(
      center: Offset(size.width / 2, size.height * 0.44),
      width: side,
      height: side,
    );
    final impl = scanner is MobileQrScanner ? scanner as MobileQrScanner : null;

    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(
          color: Colors.black,
          // Hosts without the mobile_scanner controller (unit tests, a future
          // non-camera backend) get the finder frame without a preview.
          child: impl == null
              ? const SizedBox.expand()
              : MobileScanner(controller: impl.controller),
        ),
        CustomPaint(painter: _FinderPainter(window: window)),
        Positioned(
          left: window.left,
          right: size.width - window.right,
          top: window.top + side * 0.34,
          child: Column(
            children: [
              const Icon(Icons.center_focus_weak,
                  size: 44, color: Colors.white),
              const SizedBox(height: QCopySpacing.space3),
              Text(
                hint,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: QCopyTypographyCompact.bodySm,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            child: Row(
              children: [
                IconButton(
                  onPressed: onClose,
                  icon: const Icon(Icons.arrow_back, color: Colors.white),
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                ),
                Expanded(
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Colors.white, fontSize: QCopyTypographyCompact.titleLg),
                  ),
                ),
                // Keeps the centred title truly centred against the back arrow.
                const SizedBox(width: 48),
              ],
            ),
          ),
        ),
        if (warning != null)
          Positioned(
            left: 32,
            right: 32,
            top: window.bottom + QCopySpacing.space5,
            child: Text(
              warning!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: QCopyColors.warningDark, fontSize: QCopyTypographyCompact.bodySm),
            ),
          ),
      ],
    );
  }
}

/// Scrim with a rounded cutout for the finder square, plus its four corner
/// brackets.
class _FinderPainter extends CustomPainter {
  const _FinderPainter({required this.window});

  final Rect window;

  static const double _radius = 18;
  static const double _arm = 26;
  static const double _stroke = 2.5;

  @override
  void paint(Canvas canvas, Size size) {
    final scrim = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(RRect.fromRectAndRadius(window, const Radius.circular(_radius)))
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(scrim, Paint()..color = const Color(0xB3000000));

    final bracket = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    for (final corner in _corners(window)) {
      canvas.drawPath(corner, bracket);
    }
  }

  /// The four L-shaped brackets: a straight arm, a turn on the finder radius,
  /// then the other arm.
  List<Path> _corners(Rect r) {
    final rr = Radius.circular(_radius);
    final t = _radius - _stroke / 2;

    Path corner(void Function(Path p) draw) {
      final p = Path();
      draw(p);
      return p;
    }

    return [
      // top-left
      corner((p) => p
        ..moveTo(r.left, r.top + t + _arm)
        ..lineTo(r.left, r.top + t)
        ..arcToPoint(Offset(r.left + t, r.top), radius: rr, clockwise: true)
        ..lineTo(r.left + t + _arm, r.top)),
      // top-right
      corner((p) => p
        ..moveTo(r.right - t - _arm, r.top)
        ..lineTo(r.right - t, r.top)
        ..arcToPoint(Offset(r.right, r.top + t), radius: rr, clockwise: true)
        ..lineTo(r.right, r.top + t + _arm)),
      // bottom-right
      corner((p) => p
        ..moveTo(r.right, r.bottom - t - _arm)
        ..lineTo(r.right, r.bottom - t)
        ..arcToPoint(Offset(r.right - t, r.bottom), radius: rr, clockwise: true)
        ..lineTo(r.right - t - _arm, r.bottom)),
      // bottom-left
      corner((p) => p
        ..moveTo(r.left + t + _arm, r.bottom)
        ..lineTo(r.left + t, r.bottom)
        ..arcToPoint(Offset(r.left, r.bottom - t), radius: rr, clockwise: true)
        ..lineTo(r.left, r.bottom - t - _arm)),
    ];
  }

  @override
  bool shouldRepaint(_FinderPainter old) => old.window != window;
}

class _Denied extends StatelessWidget {
  const _Denied({
    required this.l10n,
    required this.onRetry,
    required this.onManual,
  });

  final AppLocalizations l10n;
  final VoidCallback onRetry;
  final VoidCallback onManual;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(QCopySpacing.space5),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.no_photography_outlined,
                size: QCopyIconSize.xl,
                color: theme.colorScheme.error),
            const SizedBox(height: QCopySpacing.space4),
            Text(l10n.qrScanCameraDenied,
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center),
            const SizedBox(height: QCopySpacing.space2),
            Text(l10n.qrScanCameraDeniedHint,
                style: theme.textTheme.bodySmall,
                textAlign: TextAlign.center),
            const SizedBox(height: QCopySpacing.space5),
            FilledButton(onPressed: onRetry, child: Text(l10n.qrScanRetry)),
            const SizedBox(height: QCopySpacing.space2),
            TextButton(onPressed: onManual,
                child: Text(l10n.qrScanUseManual)),
          ],
        ),
      ),
    );
  }
}
