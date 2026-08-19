// T-25 (AC-T25-5): DI skeleton exposes every platform seam as a Riverpod
// provider typed against the abstract contract, so tests can inject fakes via
// ProviderScope/ProviderContainer overrides (DIP + LSP).
//
// Contract under test — di/platform_providers.dart must provide exactly:
//   keystoreProvider / clipboardProvider / notificationProvider / mdnsProvider
//   / shareReceiverProvider / qrScannerProvider / filePickerProvider
//
// Platform dispatch: iOS branch throws UnimplementedError('iOS: 下迭代');
// the Android branch is a scaffold placeholder until T-26/T-27/T-33 land.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_mobile/di/platform_providers.dart';
import 'package:qcopy_mobile/domain/seams/file_picker.dart';
import 'package:qcopy_mobile/domain/seams/qr_scanner.dart';
import 'package:qcopy_mobile/domain/seams/share_receiver.dart';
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
  void toggleTorch(bool on) {}
}

class _FakeFilePicker implements FilePickerService {
  @override
  Future<List<PickedFile>> pickMultiple() async => const [];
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

  group('iOS branch (seam reserved for the next iteration)', () {
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
    });

    test('every seam throws UnimplementedError on iOS', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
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

      expectIosReserved(keystoreProvider);
      expectIosReserved(clipboardProvider);
      expectIosReserved(notificationProvider);
      expectIosReserved(mdnsProvider);
      expectIosReserved(shareReceiverProvider);
      expectIosReserved(qrScannerProvider);
      expectIosReserved(filePickerProvider);
    });
  });

  group('Android branch (scaffold placeholder)', () {
    test('seams throw UnimplementedError placeholders until T-26/T-27/T-33',
        () {
      // In the host test VM defaultTargetPlatform is android. The skeleton
      // intentionally ships no native implementation yet; the concrete
      // AndroidKeystore/AndroidClipboard/... replace these placeholders and
      // this regression marker in their own tasks.
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(() => container.read(keystoreProvider),
          throwsUnimplementedError);
      expect(() => container.read(clipboardProvider),
          throwsUnimplementedError);
      expect(() => container.read(notificationProvider),
          throwsUnimplementedError);
      expect(() => container.read(mdnsProvider), throwsUnimplementedError);
      expect(() => container.read(shareReceiverProvider),
          throwsUnimplementedError);
      expect(() => container.read(qrScannerProvider),
          throwsUnimplementedError);
      expect(() => container.read(filePickerProvider),
          throwsUnimplementedError);
    });
  });
}
