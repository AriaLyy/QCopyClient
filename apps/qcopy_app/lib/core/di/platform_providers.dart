/// Platform-interface dependency-injection layer for the QCopy app shell.
///
/// This is the DIP boundary: the app and the sync core depend on abstract
/// contracts — kernel interfaces ([KeyStoreInterface], [ClipboardInterface],
/// [NotificationInterface], [MdnsInterface]) plus the mobile-only domain
/// seams ([ShareReceiver], [QrScannerController], [FilePickerService]) — and
/// this file wires them through Riverpod providers dispatched by host
/// platform.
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
/// * iOS branch — the same arms where the adapter is host-neutral (the
///   ed25519 keystore, the no-polling clipboard, the receive_sharing_intent
///   receiver, the mobile_scanner QR controller, the file picker, the
///   share_plus share sheet) and an iOS-specific one where the OS differs:
///   notifications ([IosNotifications], UNUserNotificationCenter). Discovery
///   rides the system responder alone ([BonsoirBackend]) behind the
///   `NSLocalNetworkUsageDescription` + `NSBonjourServices` bundle keys, which
///   is why [localNetworkAccessProvider] resolves no prompt of its own here.
/// * Tests — every provider is an override point; fakes inject via
///   ProviderScope / ProviderContainer (LSP: fakes satisfy the same contract).
library;

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/platform/mobile/android_clipboard.dart';
import 'package:qcopy_app/platform/mobile/android_keystore.dart';
import 'package:qcopy_app/platform/mobile/android_notifications.dart';
import 'package:qcopy_app/platform/mobile/ios_notifications.dart';
import 'package:qcopy_app/platform/mobile/mobile_notifications.dart';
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
import 'package:qcopy_app/platform/desktop/auto_paste.dart'
    show AutoPaste, autoPaste;
import 'package:qcopy_app/platform/desktop/clipboard_poller.dart';
import 'package:qcopy_app/platform/desktop/darwin_pasteboard_backend.dart';
import 'package:qcopy_app/platform/desktop/desktop_notification.dart';
import 'package:qcopy_app/platform/desktop/local_notifier_backend.dart';
import 'package:qcopy_app/platform/desktop/secure_keystore.dart';
import 'package:qcopy_app/platform/desktop/win_pasteboard_backend.dart';
import 'package:qcopy_app/platform/desktop_secret_store.dart';
import 'package:qcopy_app/platform/secure_storage_backend.dart';
import 'package:qcopy_app/core/router/window_intent.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Throws for a host with no arm in this file.
///
/// Every Runner host (Windows / macOS / Android / iOS) resolves, so this is the
/// no-Runner tail (a Linux `flutter run`, say). It names the host because the
/// same seam is also read during startup on hosts that legitimately have no
/// mobile surface, and a bare "unimplemented" in the log reads like a wrong
/// platform branch rather than a deliberate gap.
Never _throwUnarmedHost(TargetPlatform host) => throw UnimplementedError(
      '宿主 ${host.name} 无 QCopy Runner 臂，未实现该 seam',
    );

/// The effective host platform for provider dispatch.
///
/// Honors [debugDefaultTargetPlatformOverride] first so widget/unit tests can
/// force the Android or iOS arm on any host; production falls back to the
/// real OS (Windows/macOS desktop arms, android/iOS mobile arms).
TargetPlatform _hostTarget() {
  final o = debugDefaultTargetPlatformOverride;
  if (o != null) return o;
  if (Platform.isWindows) return TargetPlatform.windows;
  if (Platform.isMacOS) return TargetPlatform.macOS;
  return defaultTargetPlatform;
}

/// Whether the host runs one of the desktop arms (Windows / macOS).
///
/// Public because the mobile-only seams (the notification-permission gate and
/// its tap stream) must resolve to their desktop counterparts instead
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
/// directory); the mobile hosts resolve [FlutterSecureStorageBackend] —
/// EncryptedSharedPreferences whose AES keys live in the Android Keystore on
/// Android (AC-T26-1), the iOS Keychain on iOS. Tests override this provider
/// with an in-memory double so the keystore runs on the host VM without
/// platform channels.
final secureStorageBackendProvider = Provider<SecureStorageBackend>((ref) {
  final host = _hostTarget();
  if (host == TargetPlatform.windows || host == TargetPlatform.macOS) {
    return DesktopSecretStore();
  }
  return FlutterSecureStorageBackend();
});

/// Injects the [KeyStoreInterface] implementation (T-26, desktop arms T-40).
///
/// Windows / macOS: [SecureKeystore]; Android / iOS: [AndroidKeystore]. All
/// ride the single [secureStorageBackendProvider] seam, so the device key and
/// the trust material can never end up in two different stores.
final keystoreProvider = Provider<KeyStoreInterface>((ref) {
  final backend = ref.watch(secureStorageBackendProvider);
  final host = _hostTarget();
  if (host == TargetPlatform.windows || host == TargetPlatform.macOS) {
    return SecureKeystore(backend: backend);
  }
  // The ed25519 logic is host-neutral; the EncryptedSharedPreferences /
  // Keychain split lives one level down in [secureStorageBackendProvider], so
  // both mobile hosts share this adapter.
  if (host == TargetPlatform.android || host == TargetPlatform.iOS) {
    return AndroidKeystore(backend: backend);
  }
  return _throwUnarmedHost(host);
});

/// Injects the [ClipboardInterface] implementation (T-26 / T-41 desktop arm).
///
/// Windows: [PollingClipboard] over the Win32 FFI backend. macOS: the same
/// poller over the NSPasteboard ObjC-FFI backend. Android / iOS:
/// [AndroidClipboard] with the instant-read readLatest() extension.
final clipboardProvider = Provider<ClipboardInterface>((ref) {
  final host = _hostTarget();
  if (host == TargetPlatform.windows) {
    return PollingClipboard(backend: const WinPasteboardBackend());
  }
  if (host == TargetPlatform.macOS) {
    return PollingClipboard(backend: const DarwinPasteboardBackend());
  }
  // Neither mobile host may observe the pasteboard from the background, so
  // both take the same cache-and-instant-read adapter: no polling either way.
  if (host == TargetPlatform.android || host == TargetPlatform.iOS) {
    return AndroidClipboard();
  }
  return _throwUnarmedHost(host);
});

/// Injects the [NotificationInterface] implementation (T-27 / T-45 desktop
/// arm).
///
/// Windows / macOS: [DesktopNotification] over local_notifier, which drives
/// the Toast API and the macOS user notification center from one Dart surface
/// (so neither host needs runner-side native code). Android:
/// [AndroidNotifications] / iOS: [IosNotifications] (both construct purely —
/// channels are touched by the first notification/permission call only).
final notificationProvider = Provider<NotificationInterface>((ref) {
  final host = _hostTarget();
  if (host == TargetPlatform.windows || host == TargetPlatform.macOS) {
    final notifications = DesktopNotification(backend: LocalNotifierBackend());
    // File-receipt tap → file list (AC-T18-2). This is the desktop
    // counterpart of the mobile tap stream; the app shell consumes the intent
    // against the root navigator.
    notifications.onFileNotificationTap = (_) {
      windowIntentBus.emit(const WindowIntent(WindowRoutes.files));
    };
    ref.onDispose(notifications.dispose);
    return notifications;
  }
  if (host == TargetPlatform.android) {
    final notifications = AndroidNotifications();
    ref.onDispose(notifications.dispose);
    return notifications;
  }
  if (host == TargetPlatform.iOS) {
    final notifications = IosNotifications();
    ref.onDispose(notifications.dispose);
    return notifications;
  }
  return _throwUnarmedHost(host);
});

/// Mobile-only notification extension surface (progress notifications, tap
/// events, the runtime permission prompt) — ISP: this surface stays off the
/// kernel [NotificationInterface].
///
/// Resolves the same adapter instance as [notificationProvider] — typed
/// through [MobileNotifications] so the Android and iOS arms are one seam for
/// every consumer here — so kernel-driven file receipts and mobile progress
/// notifications share one notification center.
final mobileNotificationsProvider = Provider<MobileNotifications>((ref) {
  final host = _hostTarget();
  if (host == TargetPlatform.android || host == TargetPlatform.iOS) {
    return ref.watch(notificationProvider) as MobileNotifications;
  }
  return _throwUnarmedHost(host);
});

/// Host's local-network entitlement ([AndroidLocalNetworkAccess] prompts from
/// target SDK 37; iOS and macOS answer through their bundle keys and Windows
/// has nothing to ask). Read by the pairing guide to distinguish "the user has
/// not allowed LAN access" from "no hub answered",
/// and by [mdnsProvider] so both see the same answer.
final localNetworkAccessProvider = Provider<LocalNetworkAccess>((ref) {
  final host = _hostTarget();
  // Windows has no such concept, and macOS / iOS prompt on the first
  // local-network call from their bundle keys — nothing app code can read or
  // ask for (seam doc: platform/discovery/local_network_access.dart).
  if (host == TargetPlatform.windows ||
      host == TargetPlatform.macOS ||
      host == TargetPlatform.iOS) {
    return const AlwaysGrantedLocalNetwork();
  }
  if (host == TargetPlatform.android) {
    return const AndroidLocalNetworkAccess();
  }
  return _throwUnarmedHost(host);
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
/// * iOS — `[BonsoirBackend]` alone, with no new Dart arm, behind the
///   `NSLocalNetworkUsageDescription` + `NSBonjourServices` bundle keys.
final mdnsProvider = Provider<MdnsInterface>((ref) {
  final host = _hostTarget();
  // The desktop hosts own the system responder, so there is no entitlement
  // gate to consult. iOS takes the same single backend: a raw multicast socket
  // there would need com.apple.developer.networking.multicast, which Apple
  // grants case by case, and Android's multicast lock has no iOS counterpart.
  if (host == TargetPlatform.windows ||
      host == TargetPlatform.macOS ||
      host == TargetPlatform.iOS) {
    return LanMdns(backends: const [BonsoirBackend()]);
  }
  if (host == TargetPlatform.android) {
    return LanMdns(
      backends: const [RawMdnsBackend(), BonsoirBackend(id: 'nsd')],
      access: ref.watch(localNetworkAccessProvider),
    );
  }
  return _throwUnarmedHost(host);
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

/// Injects the mobile [ShareReceiver] implementation (real adapter: T-29).
///
/// One adapter for both mobile hosts: receive_sharing_intent exposes the same
/// media stream on iOS, where the intake itself is carried by the Runner's
/// share extension (see share_receiver_impl.dart). Until that target is added
/// to the iOS Runner the stream stays empty — inert, never an error, and the
/// rest of the app cannot tell the difference, which is why the on-device
/// checklist carries it rather than a unit test.
final shareReceiverProvider = Provider<ShareReceiver>((ref) {
  final host = _hostTarget();
  if (host == TargetPlatform.android || host == TargetPlatform.iOS) {
    return ShareReceiverImpl();
  }
  return _throwUnarmedHost(host);
});

/// Injects the mobile [QrScannerController] implementation (T-32:
/// MobileQrScanner via mobile_scanner on both mobile hosts; protocol parsing
/// stays in the kernel). iOS needs the NSCameraUsageDescription bundle key.
final qrScannerProvider = Provider<QrScannerController>((ref) {
  final host = _hostTarget();
  if (host == TargetPlatform.android || host == TargetPlatform.iOS) {
    return MobileQrScanner();
  }
  return _throwUnarmedHost(host);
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
/// Every Runner host shares the `file_picker` adapter — the 📎 entry exists on
/// all four, and the adapter's iOS branch already covers save-as through the
/// bytes-based path (file_picker_impl.dart).
final filePickerProvider = Provider<FilePickerService>((ref) {
  final host = _hostTarget();
  if (host == TargetPlatform.windows ||
      host == TargetPlatform.macOS ||
      host == TargetPlatform.android ||
      host == TargetPlatform.iOS) {
    return FilePickerImpl();
  }
  return _throwUnarmedHost(host);
});

/// Injects the [NearbyShare] surface (AirDrop equivalent: the OS share sheet,
/// where Android lists Quick Share peers, macOS/Windows list nearby devices).
///
/// Every Runner host binds the adapter: Android reaches Quick Share, macOS and
/// Windows reach the nearby devices offered by the share sheet, and iOS
/// reaches AirDrop through the same UIActivityViewController. Nullable
/// **on purpose**: the transcript reads this provider while building every
/// bubble, so a throw over one optional affordance would take the whole page
/// down — it stays null only where the host has no share sheet at all.
final nearbyShareProvider = Provider<NearbyShare?>((ref) {
  return const SharePlusNearbyShare();
});

/// Injects the macOS 「选中即自动填充」 seam (2026-10).
///
/// ONE instance per process, on purpose: [AutoPaste.saveFrontmost] remembers
/// the app the strip-summon came from, so the staging side and the panel side
/// must read the same object. Off macOS it resolves with `enabled == false`,
/// so every call is a no-op and the Accessibility guide stays silent without a
/// platform branch at the call sites.
final autoPasteProvider = Provider<AutoPaste>((ref) => autoPaste);
