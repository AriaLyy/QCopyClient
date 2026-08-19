/// Platform-interface dependency-injection layer for the QCopy mobile shell.
///
/// This is the DIP boundary: the app and the sync core depend on abstract
/// contracts — kernel interfaces ([KeyStoreInterface], [ClipboardInterface],
/// [NotificationInterface], [MdnsInterface]) plus the mobile-only domain
/// seams ([ShareReceiver], [QrScannerController], [FilePickerService]) — and
/// this file wires them through Riverpod providers dispatched by
/// `defaultTargetPlatform`.
///
/// Status in the T-25 scaffold (AC-T25-5):
/// * Android branch — every seam is an explicit placeholder that throws
///   [UnimplementedError]; the concrete adapters land in T-26 (keystore,
///   clipboard), T-27 (notifications) and T-29/T-32/T-33 (share receiver,
///   scanner, picker, mDNS). Each task replaces exactly one branch — the
///   surrounding seam stays untouched (OCP).
/// * iOS branch — reserved for the next iteration and throws
///   `UnimplementedError('iOS: 下迭代')` by consensus §1.
/// * Tests — every provider is an override point; fakes inject via
///   ProviderScope / ProviderContainer (LSP: fakes satisfy the same contract).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_mobile/domain/seams/file_picker.dart';
import 'package:qcopy_mobile/domain/seams/qr_scanner.dart';
import 'package:qcopy_mobile/domain/seams/share_receiver.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Throws the reserved-iOS error shared by every non-Android branch.
Never _throwIosReserved() => throw UnimplementedError('iOS: 下迭代');

// ---------------------------------------------------------------------------
// Kernel platform-interface seams
// ---------------------------------------------------------------------------

/// Injects the Android [KeyStoreInterface] implementation (real adapter: T-26).
final keystoreProvider = Provider<KeyStoreInterface>((ref) {
  if (defaultTargetPlatform == TargetPlatform.android) {
    // TODO(T-26): AndroidKeystore via flutter_secure_storage.
    throw UnimplementedError('Android: keystore lands in T-26');
  }
  return _throwIosReserved();
});

/// Injects the Android [ClipboardInterface] implementation (real adapter:
/// T-26).
final clipboardProvider = Provider<ClipboardInterface>((ref) {
  if (defaultTargetPlatform == TargetPlatform.android) {
    // TODO(T-26): AndroidClipboard (writeText + async readLatest extension).
    throw UnimplementedError('Android: clipboard lands in T-26');
  }
  return _throwIosReserved();
});

/// Injects the Android [NotificationInterface] implementation (real adapter:
/// T-27).
final notificationProvider = Provider<NotificationInterface>((ref) {
  if (defaultTargetPlatform == TargetPlatform.android) {
    // TODO(T-27): AndroidNotifications via flutter_local_notifications.
    throw UnimplementedError('Android: notifications land in T-27');
  }
  return _throwIosReserved();
});

/// Injects the Android [MdnsInterface] implementation (real adapter: T-32).
final mdnsProvider = Provider<MdnsInterface>((ref) {
  if (defaultTargetPlatform == TargetPlatform.android) {
    // TODO(T-32): BonsoirMdns (NSD `_qcopy._tcp.local`) via bonsoir.
    throw UnimplementedError('Android: mDNS lands in T-32');
  }
  return _throwIosReserved();
});

// ---------------------------------------------------------------------------
// Mobile-only domain seams
// ---------------------------------------------------------------------------

/// Injects the Android [ShareReceiver] implementation (real adapter: T-29).
final shareReceiverProvider = Provider<ShareReceiver>((ref) {
  if (defaultTargetPlatform == TargetPlatform.android) {
    // TODO(T-29): ShareReceiverImpl via receive_sharing_intent.
    throw UnimplementedError('Android: share receiver lands in T-29');
  }
  return _throwIosReserved();
});

/// Injects the Android [QrScannerController] implementation (real adapter:
/// T-32).
final qrScannerProvider = Provider<QrScannerController>((ref) {
  if (defaultTargetPlatform == TargetPlatform.android) {
    // TODO(T-32): MobileQrScanner via mobile_scanner.
    throw UnimplementedError('Android: QR scanner lands in T-32');
  }
  return _throwIosReserved();
});

/// Injects the Android [FilePickerService] implementation (real adapter:
/// T-33).
final filePickerProvider = Provider<FilePickerService>((ref) {
  if (defaultTargetPlatform == TargetPlatform.android) {
    // TODO(T-33): FilePickerImpl via file_picker.
    throw UnimplementedError('Android: file picker lands in T-33');
  }
  return _throwIosReserved();
});
