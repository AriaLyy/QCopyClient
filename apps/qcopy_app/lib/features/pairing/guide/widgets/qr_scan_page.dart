// Mobile QR scan surface for the pairing guide.
//
// The camera permission is raised here: [QrScannerController.requestCameraAccess]
// drives mobile_scanner's start(), which is what surfaces the OS dialog. A
// denial must not dead-end the wizard, so it lands on a guidance state with
// retry + manual-entry escape instead of an error.
//
// The page only ever produces a parsed [QrPayload] — address policy lives in
// the notifier, and a foreign QR (another app's code) is ignored in place so
// the preview stays live for the real one.
library;

import 'dart:async';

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

  /// Captured in [initState]: `dispose` must not touch `ref` (the element is
  /// already defunct there), but it still has to free the camera.
  late final QrScannerController _scanner;

  @override
  void initState() {
    super.initState();
    _scanner = ref.read(qrScannerProvider);
    _requestCamera();
  }

  Future<void> _requestCamera() async {
    setState(() {
      _phase = _ScanPhase.requesting;
      _sawForeignCode = false;
    });
    final granted = await _scanner.requestCameraAccess();
    if (!mounted) return;
    setState(() => _phase = granted ? _ScanPhase.scanning : _ScanPhase.denied);
    if (granted) {
      _sub ??= _scanner.detections.listen(_onDetection);
    }
  }

  void _onDetection(String raw) {
    if (_phase != _ScanPhase.scanning || !mounted) return;
    try {
      final payload = QrPayloadParser.parse(raw);
      logPipeline(_tag,
          'scanned code=${payload.pairingId} fp=${payload.fp} ttl=${payload.ttl}');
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
      appBar: AppBar(title: Text(l10n.qrScanTitle)),
      body: switch (_phase) {
        _ScanPhase.requesting =>
          const Center(child: CircularProgressIndicator()),
        _ScanPhase.denied => _Denied(
            l10n: l10n,
            onRetry: _requestCamera,
            onManual: () => Navigator.of(context).pop(),
          ),
        _ScanPhase.scanning => _Preview(
            scanner: _scanner,
            hint: l10n.qrScanHint,
            warning: _sawForeignCode ? l10n.qrScanInvalidHint : null,
          ),
      },
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({
    required this.scanner,
    required this.hint,
    required this.warning,
  });

  final QrScannerController scanner;
  final String hint;
  final String? warning;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final impl = scanner is MobileQrScanner ? scanner as MobileQrScanner : null;
    return Column(
      children: [
        Expanded(
          child: ColoredBox(
            color: Colors.black,
            // Hosts without the mobile_scanner controller (unit tests, a
            // future non-camera backend) get the frame without a preview.
            child: impl == null
                ? const Center(
                    child: Icon(Icons.qr_code_scanner,
                        size: 64, color: Colors.white38))
                : MobileScanner(controller: impl.controller),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(QCopySpacing.space4),
            child: Text(
              warning ?? hint,
              textAlign: TextAlign.center,
              style: warning == null
                  ? theme.textTheme.bodySmall
                  : theme.textTheme.bodySmall?.copyWith(
                      color: theme.brightness == Brightness.light
                          ? QCopyColors.dangerLight
                          : QCopyColors.dangerDark,
                    ),
            ),
          ),
        ),
      ],
    );
  }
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
