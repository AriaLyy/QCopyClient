// T-25 (AC-T25-5) + T-26: DI exposes every platform seam as a Riverpod
// provider typed against the abstract contract, so tests can inject fakes via
// ProviderScope/ProviderContainer overrides (DIP + LSP).
//
// Contract under test — di/platform_providers.dart must provide exactly:
//   keystoreProvider / clipboardProvider / notificationProvider / mdnsProvider
//   / shareReceiverProvider / qrScannerProvider / filePickerProvider
//
// Platform dispatch: iOS branch throws UnimplementedError('iOS: 下迭代');
// the Android branch resolves the REAL AndroidKeystore / AndroidClipboard
// adapters since T-26 (keystore via the overridable secureStorageBackendProvider
// sub-seam), AndroidNotifications since T-27 (plus mobileNotificationsProvider
// for the mobile-only extension surface), MobileQrScanner since T-32 and
// ShareReceiverImpl since T-29 (receive_sharing_intent), LanMdns +
// FilePickerImpl since T-33.
library;

import 'package:qcopy_app/platform/secure_storage_backend.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/desktop/desktop_notification.dart';
import 'package:qcopy_app/platform/mobile/android_clipboard.dart';
import 'package:qcopy_app/platform/mobile/android_keystore.dart';
import 'package:qcopy_app/platform/mobile/android_notifications.dart';
import 'package:qcopy_app/platform/discovery/lan_mdns.dart';
import 'package:qcopy_app/platform/discovery/mdns_discovery_repository.dart';
import 'package:qcopy_app/platform/mobile/qr_scanner_impl.dart';
import 'package:qcopy_app/platform/mobile/share_plus_nearby_share.dart';
import 'package:qcopy_app/platform/mobile/share_receiver_impl.dart';
import 'package:qcopy_app/platform/shared/file_picker_impl.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/domain/seams/qr_scanner.dart';
import 'package:qcopy_app/domain/seams/share_receiver.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// Fakes (LSP: behave like the real adapters without platform channels)
// ---------------------------------------------------------------------------

class _FakeKeystore implements KeyStoreInterface {
  String? publicKey;
  List<List<int>> signedChallenges = [];

  @override
  Future<String> generateKeyPair() async {
    publicKey = 'fake-public-key';
    return publicKey!;
  }

  @override
  Future<String> sign(List<int> challenge) async {
    signedChallenges.add(challenge);
    return 'fake-signature';
  }

  @override
  Future<String?> getPublicKey() async => publicKey;
}

class _FakeClipboard implements ClipboardInterface {
  final List<String> writtenTexts = [];

  @override
  ClipboardSnapshot read() => const ClipboardSnapshot(text: 'fake-clip');

  @override
  void writeText(String text) => writtenTexts.add(text);

  @override
  Stream<int> get changeCount => const Stream.empty();
}

class _FakeNotification implements NotificationInterface {
  final List<String> notifiedTitles = [];

  @override
  Future<void> notifyFile({
    required String title,
    required String body,
    String? storageKey,
  }) async {
    notifiedTitles.add(title);
  }

  @override
  Future<void> cancelAll() async {}
}

class _FakeMdns implements MdnsInterface {
  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    return const [];
  }
}

class _FakeShareReceiver implements ShareReceiver {
  final List<SharedContent> coldStart = [];

  @override
  Stream<SharedContent> get shared => const Stream.empty();

  @override
  Future<List<SharedContent>> consumeColdStart() async => coldStart;
}

class _FakeQrScanner implements QrScannerController {
  @override
  Stream<String> get detections => const Stream.empty();

  @override
  Future<bool> requestCameraAccess() async => true;

  @override
  Future<void> stop() async {}

  @override
  void toggleTorch(bool on) {}
}

class _FakeFilePicker implements FilePickerService {
  @override
  Future<List<PickedFile>> pickMultiple() async => const [];

  @override
  Future<List<PickedFile>> pickImages() async => const [];

  @override
  Future<String?> saveFileAs({
    required String fileName,
    required String sourcePath,
  }) async =>
      null;
}

// ---------------------------------------------------------------------------
// Override injection (AC-T25-5: "测试可 override")
// ---------------------------------------------------------------------------

void main() {
  group('platform seam providers accept fake overrides', () {
    late _FakeKeystore keystore;
    late _FakeClipboard clipboard;
    late _FakeNotification notification;
    late _FakeMdns mdns;
    late _FakeShareReceiver shareReceiver;
    late _FakeQrScanner qrScanner;
    late _FakeFilePicker filePicker;
    late ProviderContainer container;

    setUp(() {
      keystore = _FakeKeystore();
      clipboard = _FakeClipboard();
      notification = _FakeNotification();
      mdns = _FakeMdns();
      shareReceiver = _FakeShareReceiver();
      qrScanner = _FakeQrScanner();
      filePicker = _FakeFilePicker();
      container = ProviderContainer(
        overrides: [
          keystoreProvider.overrideWithValue(keystore),
          clipboardProvider.overrideWithValue(clipboard),
          notificationProvider.overrideWithValue(notification),
          mdnsProvider.overrideWithValue(mdns),
          shareReceiverProvider.overrideWithValue(shareReceiver),
          qrScannerProvider.overrideWithValue(qrScanner),
          filePickerProvider.overrideWithValue(filePicker),
        ],
      );
    });

    tearDown(() {
      container.dispose();
      debugDefaultTargetPlatformOverride = null;
    });

    test('every seam resolves the injected fake instance', () {
      expect(container.read(keystoreProvider), same(keystore));
      expect(container.read(clipboardProvider), same(clipboard));
      expect(container.read(notificationProvider), same(notification));
      expect(container.read(mdnsProvider), same(mdns));
      expect(container.read(shareReceiverProvider), same(shareReceiver));
      expect(container.read(qrScannerProvider), same(qrScanner));
      expect(container.read(filePickerProvider), same(filePicker));
    });

    test('fakes are callable through the abstract seams (LSP)', () async {
      await container.read(keystoreProvider).generateKeyPair();
      expect(await container.read(keystoreProvider).getPublicKey(),
          'fake-public-key');

      container.read(clipboardProvider).writeText('hello');
      expect(clipboard.writtenTexts, ['hello']);

      await container.read(notificationProvider).notifyFile(
            title: 't',
            body: 'b',
          );
      expect(notification.notifiedTitles, ['t']);

      expect(await container.read(mdnsProvider).discover(), isEmpty);
      expect(
          await container.read(shareReceiverProvider).consumeColdStart(), isEmpty);
      expect(await container.read(qrScannerProvider).requestCameraAccess(),
          isTrue);
      expect(await container.read(filePickerProvider).pickMultiple(), isEmpty);
    });

    test('seams are typed against the abstract contracts (DIP)', () {
      expect(keystoreProvider, isA<Provider<KeyStoreInterface>>());
      expect(clipboardProvider, isA<Provider<ClipboardInterface>>());
      expect(notificationProvider, isA<Provider<NotificationInterface>>());
      expect(mdnsProvider, isA<Provider<MdnsInterface>>());
      expect(shareReceiverProvider, isA<Provider<ShareReceiver>>());
      expect(qrScannerProvider, isA<Provider<QrScannerController>>());
      expect(filePickerProvider, isA<Provider<FilePickerService>>());
    });
  });

  // 4dad60b expanded the iOS arm: the host-neutral adapters resolve there and
  // only the notification adapter is still unimplemented. These expectations
  // mirror that dispatch (they were left on the pre-4dad60b "every seam
  // throws" contract and could not even compile until the missing
  // notification imports were restored).
  group('iOS branch (host-neutral adapters; notifications reserved)', () {
    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    });
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
    });

    test('notifications stay reserved on iOS', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      void expectIosReserved(ProviderListenable<Object> provider) {
        expect(
          () => container.read(provider),
          throwsA(
            isA<UnimplementedError>()
                .having((e) => e.message, 'reserved iOS message',
                    contains('iOS')),
          ),
        );
      }

      expectIosReserved(notificationProvider);
      expectIosReserved(mobileNotificationsProvider);
    });

    test('the host-neutral seams resolve their adapters on iOS', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(keystoreProvider), isA<AndroidKeystore>());
      expect(container.read(clipboardProvider), isA<AndroidClipboard>());
      expect(container.read(mdnsProvider), isA<LanMdns>());
      expect(container.read(shareReceiverProvider), isA<ShareReceiverImpl>());
      expect(container.read(qrScannerProvider), isA<MobileQrScanner>());
      expect(container.read(filePickerProvider), isA<FilePickerImpl>());
      expect(container.read(nearbyShareProvider),
          isA<SharePlusNearbyShare>());
    });
  });

  group('Android branch (T-26 + T-27: keystore/clipboard/notifications real)',
      () {
    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
    });

    test(
        'keystoreProvider resolves AndroidKeystore backed by the '
        'secureStorageBackendProvider seam (overridable with an in-memory '
        'double)',
        () {
      // In the host test VM defaultTargetPlatform is android.
      final backend = InMemorySecureStorageBackend();
      final container = ProviderContainer(
        overrides: [
          secureStorageBackendProvider.overrideWithValue(backend),
        ],
      );
      addTearDown(container.dispose);

      final keystore = container.read(keystoreProvider);
      expect(keystore, isA<AndroidKeystore>());
      expect(keystore, isA<KeyStoreInterface>());
    });

    test(
        'the wired keystore is usable end-to-end through the kernel seam '
        '(generate → getPublicKey roundtrip, LSP with the fake tests)',
        () async {
      final backend = InMemorySecureStorageBackend();
      final container = ProviderContainer(
        overrides: [
          secureStorageBackendProvider.overrideWithValue(backend),
        ],
      );
      addTearDown(container.dispose);

      final keystore = container.read(keystoreProvider);
      final pubB64 = await keystore.generateKeyPair();
      expect(await keystore.getPublicKey(), pubB64);
      // The seed landed in the injected backend, not in any channel.
      expect(await backend.read(AndroidKeystore.privateKeyKey), isNotNull);
    });

    test(
        'secureStorageBackendProvider defaults to the flutter_secure_storage '
        'backend in production (a SecureStorageBackend, no channels touched '
        'at construction)',
        () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(secureStorageBackendProvider),
          isA<SecureStorageBackend>());
    });

    test(
        'clipboardProvider resolves AndroidClipboard on Android (typed '
        'against the kernel ClipboardInterface)',
        () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final clipboard = container.read(clipboardProvider);
      expect(clipboard, isA<AndroidClipboard>());
      expect(clipboard, isA<ClipboardInterface>());
    });

    test(
        'qrScannerProvider resolves MobileQrScanner on Android (typed '
        'against the mobile QrScannerController seam, T-32)',
        () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final scanner = container.read(qrScannerProvider);
      expect(scanner, isA<MobileQrScanner>());
      expect(scanner, isA<QrScannerController>());
    });

    test(
        'shareReceiverProvider resolves the real ShareReceiverImpl (T-29) and '
        'the file picker resolves its adapter (T-33)',
        () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(shareReceiverProvider),
          isA<ShareReceiverImpl>());
      // mDNS resolves the converged LanMdns with the Android backend pair —
      // raw sockets racing system NSD, both counted in the discover log — and
      // the kernel DiscoveryRepository seam wraps it (AC-T33-3 wiring).
      expect(container.read(mdnsProvider), isA<LanMdns>());
      expect((container.read(mdnsProvider) as LanMdns).backendIds,
          containsAllInOrder(['raw', 'nsd']));
      expect(container.read(discoveryRepositoryProvider),
          isA<MdnsDiscoveryRepository>());
      // 📎 attach: the seam resolves, so the assistant input bar no longer
      // throws on a tap (US-T05 AC4).
      expect(container.read(filePickerProvider), isA<FilePickerImpl>());
    });
  });

  group('notification seam (T-27 real adapter wiring)', () {
    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
    });
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    for (final host in [TargetPlatform.windows, TargetPlatform.macOS]) {
      test('${host.name} uses the desktop notification adapter', () {
        debugDefaultTargetPlatformOverride = host;
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final notifications = container.read(notificationProvider);
        expect(notifications, isA<DesktopNotification>());
        expect((notifications as DesktopNotification).onFileNotificationTap,
            isNotNull);
        expect(() => container.read(mobileNotificationsProvider),
            throwsA(isA<UnimplementedError>()));
      });
    }

    test('notificationProvider resolves AndroidNotifications without touching '
        'platform channels at construction', () {
      // No mock handler is installed: constructing the adapter must be pure.
      // Lazy initialization defers all channel work to the first call.
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifications = container.read(notificationProvider);
      expect(notifications, isA<AndroidNotifications>());
      expect(container.read(mobileNotificationsProvider), same(notifications));
    });

    test('notification adapters stay reserved on iOS', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(() => container.read(notificationProvider),
          throwsA(isA<UnimplementedError>().having(
              (e) => e.message, 'reserved iOS message', contains('iOS'))));
      expect(() => container.read(mobileNotificationsProvider),
          throwsA(isA<UnimplementedError>().having(
              (e) => e.message, 'reserved iOS message', contains('iOS'))));
    });
  });

  group('nearby share seam (optional capability, never a throw)', () {
    test('Android binds the system share sheet (Quick Share target)', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(nearbyShareProvider),
          isA<SharePlusNearbyShare>());
    });

    test('the reserved iOS host now binds the share sheet too', () {
      // 4dad60b made iOS resolve the share_plus sheet (AirDrop) like every
      // other Runner host; the provider never throws, it stays nullable for
      // the surfaces that genuinely have no sheet.
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final container = ProviderContainer();
      addTearDown(container.dispose);
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      expect(container.read(nearbyShareProvider), isA<SharePlusNearbyShare>());
    });
  });
}

/// In-memory [SecureStorageBackend] double (same contract the keystore unit
/// tests use) so the DI wiring is exercised without platform channels.
class InMemorySecureStorageBackend implements SecureStorageBackend {
  final Map<String, String> _store = {};

  @override
  Future<String?> read(String key) async => _store[key];

  @override
  Future<void> write(String key, String value) async {
    _store[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _store.remove(key);
  }
}
