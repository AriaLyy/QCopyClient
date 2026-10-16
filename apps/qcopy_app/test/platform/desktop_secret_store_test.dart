// DesktopSecretStore — file-backed credential store tests.
//
// Pins the properties the keystore and trust store rely on: absent reads as
// null, writes are visible to the next read, no temp file survives, and the
// file name derived from a key can never escape the credentials directory.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/desktop_secret_store.dart';

void main() {
  late Directory root;
  late DesktopSecretStore store;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('qcopy-secrets-test');
    store = DesktopSecretStore(directory: () async => root);
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('writes and reads back a value', () async {
    await store.write('qcopy.ed25519.seed', 'aGVsbG8=');
    expect(await store.read('qcopy.ed25519.seed'), 'aGVsbG8=');
  });

  test('a second write replaces the value', () async {
    await store.write('qcopy.device_id', 'dev-1');
    await store.write('qcopy.device_id', 'dev-2');
    expect(await store.read('qcopy.device_id'), 'dev-2');
  });

  test('reading an absent key yields null, not a missing-file error', () async {
    expect(await store.read('qcopy.server_fingerprint'), isNull);
  });

  test('delete removes the value and tolerates an absent key', () async {
    await store.write('qcopy.hub_address', '10.0.0.1:19444');
    await store.delete('qcopy.hub_address');
    expect(await store.read('qcopy.hub_address'), isNull);
    await store.delete('qcopy.hub_address');
  });

  test('no staging file survives a write', () async {
    await store.write('qcopy.server_cert_pem', '-----BEGIN');
    expect(File('${root.path}/qcopy.server_cert_pem.tmp').existsSync(), isFalse);
  });

  test('keys that could escape the directory are refused', () async {
    for (final bad in ['../evil', 'a/b', 'with space', '', '..']) {
      expect(
        () => store.write(bad, 'x'),
        throwsArgumentError,
        reason: '"$bad" must not become a file name',
      );
    }
  });

  test('stored values are readable only by the owner', () async {
    await store.write('qcopy.ed25519.pubkey', 'AAA=');
    final mode =
        File('${root.path}/qcopy.ed25519.pubkey').statSync().mode & 0x1FF;

    expect(mode, 0x180, reason: 'expected mode 0600');
  }, skip: Platform.isWindows ? 'POSIX file modes only' : false);
}
