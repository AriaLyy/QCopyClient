/// Platform-interface dependency-injection layer for the QCopy app shell.
///
/// This is the DIP boundary: the app and the sync core depend on abstract
/// contracts — kernel interfaces ([KeyStoreInterface], [ClipboardInterface],
/// [NotificationInterface], [MdnsInterface]) plus the mobile-only domain
/// seams ([ShareReceiver], [QrScannerController], [FilePickerService]) — and
/// this file wires them through Riverpod providers dispatched by host
/// platform (desktop arms added in T-104; iOS reserved).
///
/// Status:
/// * Windows / macOS — keystore ([SecureKeystore] over the
///   [SecureStorageKeychainBackend]), clipboard ([PollingClipboard] with the
///   Win32 FFI backend on Windows), notifications ([DesktopNotification] with
///   local_notifier on Windows) and mDNS ([BonjourMdns]).
/// * Android branch — keystore, clipboard, notifications, share receiver,
///   QR scanner and mDNS resolve the real adapters ([AndroidKeystore] via the
///   [secureStorageBackendProvider] sub-seam, [AndroidClipboard],
///   [AndroidNotifications] plus [mobileNotificationsProvider] for the
///   mobile-only extension surface, [ShareReceiverImpl] via
///   receive_sharing_intent (T-29), [MobileQrScanner] via mobile_scanner,
///   [BonsoirMdns] via bonsoir NSD (T-33) exposed both directly through
///   [mdnsProvider] and through the kernel [discoveryRepositoryProvider]),
///   plus the pairing trust stores ([SecureTrustStore] →
///   [fingerprintStoreProvider] / [deviceIdStoreProvider]); the file picker
///   remains an explicit placeholder that throws [UnimplementedError]. Each
///   task replaces exactly one branch — the surrounding seam stays untouched
///   (OCP).
/// * iOS branch — reserved for the next iteration and throws
///   `UnimplementedError('iOS: 下迭代')` by consensus §1.
/// * Tests — every provider is an override point; fakes inject via
///   ProviderScope / ProviderContainer (LSP: fakes satisfy the same contract).
library;

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/platform/mobile/android_clipboard.dart';
import 'package:qcopy_app/platform/mobile/android_keystore.dart';
import 'package:qcopy_app/platform/mobile/android_notifications.dart';
import 'package:qcopy_app/platform/mobile/bonsoir_mdns.dart';
import 'package:qcopy_app/platform/mobile/qr_scanner_impl.dart';
import 'package:qcopy_app/platform/mobile/secure_trust_store.dart';
import 'package:qcopy_app/platform/mobile/share_receiver_impl.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/domain/seams/qr_scanner.dart';
import 'package:qcopy_app/domain/seams/share_receiver.dart';
import 'package:qcopy_app/domain/usecases/pair_via_qr.dart' show DeviceIdStore;
import 'package:qcopy_app/platform/desktop/bonjour_mdns.dart';
import 'package:qcopy_app/platform/desktop/clipboard_poller.dart';
import 'package:qcopy_app/platform/desktop/desktop_notification.dart';
import 'package:qcopy_app/platform/desktop/keychain_backend.dart';
import 'package:qcopy_app/platform/desktop/local_notifier_backend.dart';
import 'package:qcopy_app/platform/desktop/secure_keystore.dart';
import 'package:qcopy_app/platform/desktop/win_pasteboard_backend.dart';
import 'package:qcopy_app/core/di/desktop_providers.dart' show kHostIsWindows;
import 'package:qcopy_sync/qcopy_sync.dart';

/// Throws the reserved-iOS error shared by every non-Android branch.
Never _throwIosReserved() => throw UnimplementedError('iOS: 下迭代');

// ---------------------------------------------------------------------------
// Kernel platform-interface seams
// ---------------------------------------------------------------------------

/// Secure-storage backend used by [keystoreProvider] (T-26 sub-seam,
/// mirroring the desktop `keychainBackendProvider` pattern).
///
/// In production this resolves [FlutterSecureStorageBackend] —
/// flutter_secure_storage with EncryptedSharedPreferences, whose AES keys
/// live in the Android Keystore (AC-T26-1). Tests override this provider
/// with an in-memory double to run the keystore on the host VM without
/// platform channels.
final secureStorageBackendProvider = Provider<SecureStorageBackend>((ref) {
  return FlutterSecureStorageBackend();
});

/// Injects the Android [KeyStoreInterface] implementation (T-26).
///
/// Resolves [AndroidKeystore] backed by the [secureStorageBackendProvider]
/// sub-seam; the ed25519 seed never leaves the secure-storage boundary.
final keystoreProvider = Provider<KeyStoreInterface>((ref) {
  if (defaultTargetPlatform == TargetPlatform.android) {
    return AndroidKeystore(backend: ref.watch(secureStorageBackendProvider));
  }
  return _throwIosReserved();
});

/// Injects the Android [ClipboardInterface] implementation (T-26).
///
/// Resolves [AndroidClipboard]: writeText → system clipboard, async
/// readLatest() extension for the instant-read flow, and a never-emitting
/// changeCount (BR-T04: no background clipboard polling on Android).
final clipboardProvider = Provider<ClipboardInterface>((ref) {
  if (defaultTargetPlatform == TargetPlatform.android) {
    return AndroidClipboard();
  }
  return _throwIosReserved();
});

/// Injects the Android [NotificationInterface] implementation (real adapter:
/// T-27).
///
/// [AndroidNotifications] construction is pure — platform channels are only
/// touched by the first notification/permission call (lazy initialization) —
/// so resolving this provider needs no channel mocks in tests.
final notificationProvider = Provider<NotificationInterface>((ref) {
  if (defaultTargetPlatform == TargetPlatform.android) {
    final notifications = AndroidNotifications();
    ref.onDispose(notifications.dispose);
    return notifications;
  }
  return _throwIosReserved();
});

/// Mobile-only notification extension surface (progress notifications, tap
/// events, POST_NOTIFICATIONS permission) — ISP: this surface stays off the
/// kernel [NotificationInterface].
///
/// Resolves the same [AndroidNotifications] instance as [notificationProvider]
/// so kernel-driven file receipts and mobile progress notifications share one
/// notification center.
final mobileNotificationsProvider = Provider<AndroidNotifications>((ref) {
  if (defaultTargetPlatform == TargetPlatform.android) {
    return ref.watch(notificationProvider) as AndroidNotifications;
  }
  return _throwIosReserved();
});

/// Injects the Android [MdnsInterface] implementation (real adapter: T-33).
///
/// Resolves [BonsoirMdns]: NSD `_qcopy._tcp.local` browsing via the `bonsoir`
/// plugin. Construction is pure — platform channels are only touched inside
/// `discover()` (lazy) — so resolving this provider needs no channel mocks in
/// tests; tests override it with a fake [MdnsInterface] anyway (LSP).
final mdnsProvider = Provider<MdnsInterface>((ref) {
  if (defaultTargetPlatform == TargetPlatform.android) {
    return BonsoirMdns();
  }
  return _throwIosReserved();
});

/// Kernel [DiscoveryRepository] seam for the mobile app (T-33, AC-T33-3).
///
/// The pairing UI consumes the kernel domain abstraction; this provider wires
/// it to the mobile-side bridge ([MdnsDiscoveryRepository]) which delegates to
/// the injected [MdnsInterface] adapter above.
final discoveryRepositoryProvider = Provider<DiscoveryRepository>((ref) {
  return MdnsDiscoveryRepository(mdns: ref.watch(mdnsProvider));
});

// ---------------------------------------------------------------------------
// Mobile-only domain seams
// ---------------------------------------------------------------------------

/// Injects the Android [ShareReceiver] implementation (real adapter: T-29).
final shareReceiverProvider = Provider<ShareReceiver>((ref) {
  if (defaultTargetPlatform == TargetPlatform.android) {
    return ShareReceiverImpl();
  }
  return _throwIosReserved();
});

/// Injects the Android [QrScannerController] implementation (T-32:
/// MobileQrScanner via mobile_scanner; protocol parsing stays in the kernel).
final qrScannerProvider = Provider<QrScannerController>((ref) {
  if (defaultTargetPlatform == TargetPlatform.android) {
    return MobileQrScanner();
  }
  return _throwIosReserved();
});

/// Shared trust-material holder for the pairing module (T-32): the server
/// fingerprint + hub-assigned device_id, stored via the same secure-storage
/// sub-seam as the ed25519 key (BR-T05: no private key here).
final secureTrustStoreProvider = Provider<SecureTrustStore>((ref) {
  return SecureTrustStore(backend: ref.watch(secureStorageBackendProvider));
});

/// Kernel [FingerprintStore] seam for the mobile app (T-32).
final fingerprintStoreProvider = Provider<FingerprintStore>((ref) {
  return ref.watch(secureTrustStoreProvider).fingerprintStore;
});

/// Mobile [DeviceIdStore] seam (T-32, AC-T32-7).
final deviceIdStoreProvider = Provider<DeviceIdStore>((ref) {
  return ref.watch(secureTrustStoreProvider).deviceIdStore;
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
