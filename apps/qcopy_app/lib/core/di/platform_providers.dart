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
/// * Windows / macOS — keystore ([SecureKeystore] over
///   [DesktopSecretStore]), clipboard ([PollingClipboard] over the
///   per-host FFI pasteboard backend), notifications ([DesktopNotification]
///   over local_notifier) and mDNS ([LanMdns] over the Bonjour backend).
/// * Android branch — keystore, clipboard, notifications, share receiver,
///   QR scanner and mDNS resolve the real adapters ([AndroidKeystore] via the
///   [secureStorageBackendProvider] sub-seam, [AndroidClipboard],
///   [AndroidNotifications] plus [mobileNotificationsProvider] for the
///   mobile-only extension surface, [ShareReceiverImpl] via
///   receive_sharing_intent (T-29), [MobileQrScanner] via mobile_scanner,
///   [LanMdns] racing the raw-socket and NSD backends (T-33) exposed both
///   directly through
///   [mdnsProvider] and through the kernel [discoveryRepositoryProvider]),
///   plus the pairing trust stores ([SecureTrustStore] →
///   [fingerprintStoreProvider] / [deviceIdStoreProvider]) and the 📎 file
///   picker ([FilePickerImpl], T-33 — Android and desktop arms). Each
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
import 'package:qcopy_app/platform/discovery/access/android_local_network.dart';
import 'package:qcopy_app/platform/discovery/backends/bonsoir_backend.dart';
import 'package:qcopy_app/platform/discovery/backends/raw_mdns_backend.dart';
import 'package:qcopy_app/platform/discovery/lan_mdns.dart';
import 'package:qcopy_app/platform/discovery/local_network_access.dart';
import 'package:qcopy_app/platform/discovery/mdns_discovery_repository.dart';
import 'package:qcopy_app/platform/mobile/qr_scanner_impl.dart';
import 'package:qcopy_app/platform/mobile/secure_trust_store.dart';
import 'package:qcopy_app/platform/mobile/share_plus_nearby_share.dart';
import 'package:qcopy_app/platform/mobile/share_receiver_impl.dart';
import 'package:qcopy_app/platform/shared/file_picker_impl.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/domain/seams/nearby_share.dart';
import 'package:qcopy_app/domain/seams/qr_scanner.dart';
import 'package:qcopy_app/domain/seams/share_receiver.dart';
import 'package:qcopy_app/domain/usecases/pair_via_qr.dart' show DeviceIdStore;
import 'package:qcopy_app/platform/desktop/clipboard_poller.dart';
import 'package:qcopy_app/platform/desktop/darwin_pasteboard_backend.dart';
import 'package:qcopy_app/platform/desktop/desktop_notification.dart';
import 'package:qcopy_app/platform/desktop/local_notifier_backend.dart';
import 'package:qcopy_app/platform/desktop/macos_pasteboard_backend.dart';
import 'package:qcopy_app/platform/desktop/secure_keystore.dart';
import 'package:qcopy_app/platform/desktop/win_pasteboard_backend.dart';
import 'package:qcopy_app/platform/desktop_secret_store.dart';
import 'package:qcopy_app/platform/secure_storage_backend.dart';
import 'package:qcopy_app/core/di/desktop_providers.dart' show kHostIsWindows;
import 'package:qcopy_app/core/router/window_intent.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Throws the reserved-iOS error shared by every non-Android branch.
///
/// Names the actual host too: the same reserved seam gets hit on Windows
/// during startup, and a bare "iOS: 下迭代" in the log reads like a wrong
/// platform branch rather than an unimplemented surface.
Never _throwIosReserved() => throw UnimplementedError(
      'iOS: 下迭代（当前宿主 ${defaultTargetPlatform.name} 未实现该 seam）',
    );

/// The effective host platform for provider dispatch.
///
/// Honors [debugDefaultTargetPlatformOverride] first so widget/unit tests can
/// force the Android or iOS arm on any host; production falls back to the
/// real OS (Windows/macOS desktop arms, android mobile arm).
TargetPlatform _hostTarget() {
  final o = debugDefaultTargetPlatformOverride;
  if (o != null) return o;
  if (Platform.isWindows) return TargetPlatform.windows;
  if (Platform.isMacOS) return TargetPlatform.macOS;
  return defaultTargetPlatform;
}

/// Whether the host runs one of the desktop arms (Windows / macOS).
///
/// Public because the mobile-only seams (the Android notification-permission
/// gate and its tap stream) must resolve to their desktop counterparts instead
/// of throwing when a desktop host walks the receive pipeline.
bool get hostIsDesktopArm =>
    _hostTarget() == TargetPlatform.windows ||
    _hostTarget() == TargetPlatform.macOS;

/// Whether the shell renders with the desktop density (style guide §3).
///
/// Same dispatch as the platform arms so tests can force either density via
/// [debugDefaultTargetPlatformOverride].
final desktopDensityProvider = Provider<bool>((ref) => hostIsDesktopArm);

/// Whether the host is a pointer-driven desktop arm (Windows / macOS).
///
/// Consumed by the shell's 480–640 gap band (a desktop window there mounts
/// the 72px icon rail; a phone keeps the bare mobile layout) and by the
/// shared context menu (pointer host → cursor-positioned `showMenu`, touch
/// host → bottom sheet). Startup constant — the host never changes at
/// runtime; tests force it via [debugDefaultTargetPlatformOverride] like the
/// platform arms above.
final isDesktopHostProvider = Provider<bool>((ref) => hostIsDesktopArm);

// ---------------------------------------------------------------------------
// Kernel platform-interface seams
// ---------------------------------------------------------------------------

/// Secure-storage backend: one seam, per-host implementation.
///
/// Desktop resolves [DesktopSecretStore] (user-only files under the app-support
/// directory); Android resolves [FlutterSecureStorageBackend] —
/// EncryptedSharedPreferences whose AES keys live in the Android Keystore
/// (AC-T26-1). Tests override this provider with an in-memory double so the
/// keystore runs on the host VM without platform channels.
final secureStorageBackendProvider = Provider<SecureStorageBackend>((ref) {
  final host = _hostTarget();
  if (host == TargetPlatform.windows || host == TargetPlatform.macOS) {
    return DesktopSecretStore();
  }
  return FlutterSecureStorageBackend();
});

/// Injects the [KeyStoreInterface] implementation (T-26, desktop arms T-40).
///
/// Windows / macOS: [SecureKeystore]. Android: [AndroidKeystore]. Both ride
/// the single [secureStorageBackendProvider] seam, so the device key and the
/// trust material can never end up in two different stores.
final keystoreProvider = Provider<KeyStoreInterface>((ref) {
  final backend = ref.watch(secureStorageBackendProvider);
  final host = _hostTarget();
  if (host == TargetPlatform.windows || host == TargetPlatform.macOS) {
    return SecureKeystore(backend: backend);
  }
  if (defaultTargetPlatform == TargetPlatform.android) {
    return AndroidKeystore(backend: backend);
  }
  return _throwIosReserved();
});

/// Injects the [ClipboardInterface] implementation (T-26 / T-41 desktop arm).
///
/// Windows: [PollingClipboard] over the Win32 FFI backend. macOS: the same
/// poller over the NSPasteboard ObjC-FFI backend. Android: [AndroidClipboard]
/// with the instant-read readLatest() extension.
final clipboardProvider = Provider<ClipboardInterface>((ref) {
  final host = _hostTarget();
  if (host == TargetPlatform.windows) {
    return PollingClipboard(backend: const WinPasteboardBackend());
  }
  if (host == TargetPlatform.macOS) {
    return PollingClipboard(backend: const DarwinPasteboardBackend());
  }
  if (defaultTargetPlatform == TargetPlatform.android) {
    return AndroidClipboard();
  }
  return _throwIosReserved();
});

/// Injects the [NotificationInterface] implementation (T-27 / T-45 desktop
/// arm).
///
/// Windows / macOS: [DesktopNotification] over local_notifier, which drives
/// the Toast API and the macOS user notification center from one Dart surface
/// (so neither host needs runner-side native code). Android:
/// [AndroidNotifications] (construction is pure — channels are touched by
/// the first notification/permission call only).
final notificationProvider = Provider<NotificationInterface>((ref) {
  final host = _hostTarget();
  if (host == TargetPlatform.windows || host == TargetPlatform.macOS) {
    final notifications = DesktopNotification(backend: LocalNotifierBackend());
    // File-receipt tap → file list (AC-T18-2). This is the desktop
    // counterpart of Android's tap stream; the app shell consumes the intent
    // against the root navigator.
    notifications.onFileNotificationTap = (_) {
      windowIntentBus.emit(const WindowIntent(WindowRoutes.files));
    };
    ref.onDispose(notifications.dispose);
    return notifications;
  }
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

/// Host's local-network entitlement ([AndroidLocalNetworkAccess] prompts from
/// target SDK 37; desktop has nothing to ask). Read by the pairing guide to
/// distinguish "the user has not allowed LAN access" from "no hub answered",
/// and by [mdnsProvider] so both see the same answer.
final localNetworkAccessProvider = Provider<LocalNetworkAccess>((ref) {
  if (_hostTarget() == TargetPlatform.windows ||
      _hostTarget() == TargetPlatform.macOS) {
    return const AlwaysGrantedLocalNetwork();
  }
  if (defaultTargetPlatform == TargetPlatform.android) {
    return const AndroidLocalNetworkAccess();
  }
  return _throwIosReserved();
});

/// Injects the [MdnsInterface] implementation — one [LanMdns], per-host
/// backends.
///
/// The host difference is real, so it is modelled instead of averaged out:
/// * Windows / macOS — the system Bonjour responder ([BonsoirBackend]); the OS
///   owns the local-network entitlement there, so no gate is consulted.
/// * Android — the raw-socket mDNS backend and the system NSD backend race in
///   the same window, and their per-backend counters are logged
///   (`mdns.discover … raw=N nsd=M`). System NSD on Android 16 / MIUI was
///   reported as the failing path, but that claim rests on an in-app
///   `/proc/net/igmp` probe the SELinux policy denies outright, so the two
///   transports are measured against each other rather than one being
///   declared the winner. Android is also the only host with a local-network
///   runtime permission ([AndroidLocalNetworkAccess], enforced from target
///   SDK 37).
/// * iOS — reserved; when the Runner lands it is `[BonsoirBackend]` plus the
///   `NSLocalNetworkUsageDescription` bundle key, with no new Dart arm.
final mdnsProvider = Provider<MdnsInterface>((ref) {
  if (_hostTarget() == TargetPlatform.windows ||
      _hostTarget() == TargetPlatform.macOS) {
    return LanMdns(backends: const [BonsoirBackend()]);
  }
  if (defaultTargetPlatform == TargetPlatform.android) {
    return LanMdns(
      backends: const [RawMdnsBackend(), BonsoirBackend(id: 'nsd')],
      access: ref.watch(localNetworkAccessProvider),
    );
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

/// Injects the [FilePickerService] implementation (T-33, US-T05 AC4).
///
/// Android and both desktop arms share the `file_picker` adapter — the 📎
/// entry exists on every host; iOS stays reserved (consensus §1).
final filePickerProvider = Provider<FilePickerService>((ref) {
  if (_hostTarget() == TargetPlatform.windows ||
      _hostTarget() == TargetPlatform.macOS) {
    return FilePickerImpl();
  }
  if (defaultTargetPlatform == TargetPlatform.android) {
    return FilePickerImpl();
  }
  return _throwIosReserved();
});

/// Injects the [NearbyShare] surface (AirDrop equivalent: the OS share sheet,
/// where Android lists Quick Share peers, macOS/Windows list nearby devices).
///
/// Every arm with a share_plus implementation binds the adapter (Android,
/// macOS, Windows); only the reserved iOS Runner resolves **null**. Nullable
/// instead of [_throwIosReserved] on purpose: the transcript reads this
/// provider while building every bubble, so a throw over one optional
/// affordance would take the whole page down.
final nearbyShareProvider = Provider<NearbyShare?>((ref) {
  if (defaultTargetPlatform == TargetPlatform.iOS) return null;
  return const SharePlusNearbyShare();
});
