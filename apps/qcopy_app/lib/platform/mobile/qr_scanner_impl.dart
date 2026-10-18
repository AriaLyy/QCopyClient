// T-32 (tech design §2/§3): the Android [QrScannerController] implementation
// wrapping mobile_scanner.
//
// The seam (domain/seams/qr_scanner.dart) stays protocol-blind: this class
// only surfaces raw decoded strings and camera access; qcopy://pair parsing
// and validation live in the kernel QrPayloadParser via MobilePairingFlow.
//
// Runs only on a real device/emulator (platform channels); host-VM tests
// exercise the seam through fakes (see pairing providers tests). Real-device
// verification is on the T-37 manual checklist.
library;

import 'dart:async';

import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qcopy_app/domain/seams/qr_scanner.dart';

/// mobile_scanner-backed camera QR scanner (Android).
class MobileQrScanner implements QrScannerController {
  /// Constructs the scanner over an injectable controller (tests may pass
  /// a configured instance; production takes the default).
  MobileQrScanner({MobileScannerController? controller})
      : _controller = controller ??
            MobileScannerController(
              // Permission + start are driven explicitly by
              // [requestCameraAccess] so the guidance state (PM decision 3)
              // can react to denial before any preview attaches.
              autoStart: false,
            );

  final MobileScannerController _controller;

  /// The underlying controller, exposed so the presentation layer can embed
  /// the live [MobileScanner] preview over the same camera instance.
  MobileScannerController get controller => _controller;

  @override
  Stream<String> get detections => _controller.barcodes.expand((capture) {
        return [
          for (final barcode in capture.barcodes)
            if (barcode.rawValue != null) barcode.rawValue!,
        ];
      });

  @override
  Future<bool> requestCameraAccess() async {
    try {
      await _controller.start();
      return true;
    } on MobileScannerException {
      // Permission denial routes to the manual-fallback guidance state
      // (PM decision 3). Any other camera failure (missing hardware,
      // controller state) surfaces the same guidance — manual entry is the
      // only path that keeps working without a camera.
      return false;
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _controller.stop();
    } on MobileScannerException {
      // Stopping a controller that never started (or that the OS already
      // tore down) leaves nothing to release.
    }
  }

  @override
  void toggleTorch(bool on) {
    unawaited(_controller.toggleTorch());
  }

  /// Releases the underlying controller when the scan page is left
  /// (UI §5.3: camera lifecycle — dispose on route exit).
  void dispose() {
    unawaited(_controller.dispose());
  }
}
