// T-32 (tech design §2/§3): the Android [QrScannerController] implementation
// wrapping mobile_scanner.
//
// The seam (domain/seams/qr_scanner.dart) stays protocol-blind: this class
// only surfaces raw decoded strings and camera access; qcopy://pair parsing
// and validation live in the kernel QrPayloadParser.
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
            // autoStart stays at the plugin default (true): in debug builds
            // the MobileScanner widget force-stops any camera the app opened
            // before it mounted (its hot-restart guard) and then starts its
            // own, so a manual pre-start here leaves a black preview.
            MobileScannerController();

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

  /// Reports the outcome of the camera permission the running `MobileScanner`
  /// widget triggers, instead of opening the camera itself.
  ///
  /// The plugin's controller is a `ValueNotifier`; it settles once the native
  /// side has either started (granted) or reported `permissionDenied`. A host
  /// that never shows the widget (a unit test, or a page that decides to fall
  /// back first) times out into the same "not granted" answer, which routes
  /// the user to the manual path rather than hanging the wizard.
  @override
  Future<bool> requestCameraAccess() async {
    final settled = Completer<bool>();

    void listener() {
      final state = _controller.value;
      if (!state.isInitialized && state.error == null) return;
      if (!settled.isCompleted) settled.complete(state.hasCameraPermission);
    }

    _controller.addListener(listener);
    listener();
    try {
      return await settled.future.timeout(
        const Duration(seconds: 10),
        onTimeout: () => false,
      );
    } finally {
      _controller.removeListener(listener);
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
