// T-14 RED: PairDeviceUseCase — AC-T14-5 (skip pairing once already paired,
// unless the private key is missing or the device was revoked).
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  late InMemoryPairKeyStore keystore;
  late InMemoryPairFingerprintStore fingerprintStore;
  late PairDeviceUseCase useCase;

  setUp(() {
    keystore = InMemoryPairKeyStore();
    fingerprintStore = InMemoryPairFingerprintStore();
    useCase = PairDeviceUseCase(
      keystore: keystore,
      fingerprintStore: fingerprintStore,
    );
  });

  group('AC-T14-5: needsPairing', () {
    test('true when neither a key pair nor a fingerprint exists (first run)',
        () async {
      expect(await useCase.needsPairing(), isTrue);
    });

    test('true when a key pair exists but no fingerprint is persisted',
        () async {
      await keystore.generateKeyPair();
      expect(await useCase.needsPairing(), isTrue);
    });

    test('true when a fingerprint is persisted but the private key is missing '
        '(lost / reinstalled / revoked wipe)', () async {
      await fingerprintStore.setFingerprint('abcdef0123456789');
      // No key pair generated → simulates private-key loss.
      expect(await useCase.needsPairing(), isTrue);
    });

    test('false once BOTH the key pair and the fingerprint are present '
        '(pairing succeeded → skip the guide)', () async {
      await keystore.generateKeyPair();
      await fingerprintStore.setFingerprint('abcdef0123456789');
      expect(await useCase.needsPairing(), isFalse);
    });
  });
}

class InMemoryPairKeyStore implements KeyStoreInterface {
  bool _hasKey = false;

  @override
  Future<String> generateKeyPair() async {
    _hasKey = true;
    return 'generated-pub';
  }

  @override
  Future<String?> getPublicKey() async => _hasKey ? 'generated-pub' : null;

  @override
  Future<String> sign(List<int> data) async => 'sig';
}

class InMemoryPairFingerprintStore implements FingerprintStore {
  String? _value;
  @override
  Future<String?> getFingerprint() async => _value;
  @override
  Future<void> setFingerprint(String fingerprint) async => _value = fingerprint;
  @override
  Future<void> close() async {}
}
