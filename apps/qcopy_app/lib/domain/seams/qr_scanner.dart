/// Mobile-only camera QR-scanner seam (tech design §3, DIP boundary).
///
/// Emits raw code content only — payload parsing/validation stays in the
/// kernel `QrPayloadParser`, so this seam never learns protocol details
/// (SRP). The concrete Android implementation (mobile_scanner, T-32) and the
/// iOS reservation live behind this abstraction.
///
/// This file is pure Dart (zero Flutter dependency).
library;

/// Contract for the camera QR scanner (DIP seam).
abstract class QrScannerController {
  /// Stream of raw decoded code contents (may emit multiple times; the
  /// caller deduplicates / validates via the kernel parser).
  Stream<String> get detections;

  /// Requests camera access.
  ///
  /// Returns false when denied — the caller routes to the manual
  /// host:port fallback (PM decision 3).
  Future<bool> requestCameraAccess();

  /// Releases the camera for this scan session without destroying the
  /// controller, so a second scan can start it again.
  Future<void> stop();

  /// Toggles the torch (null-op on hardware without one).
  void toggleTorch(bool on);
}
