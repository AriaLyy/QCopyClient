// Single composition point for the pairing clients (contract v1.2.1 §3.4.1).
//
// Both pairing surfaces — the mobile scan/manual flow and the desktop guide —
// drive the same REST hello/complete handshake against the hub. The service
// used to be declared in each feature module, and only the desktop copy was
// ever wired: the mobile one stayed an `UnimplementedError` placeholder, so
// every Android pairing attempt threw. Keeping one declaration here means a
// future hub-side change lands in exactly one place.
library;

import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// The kernel [PairingService]: REST SPAKE2 `hello`/`complete` over the
/// pure-Dart SPAKE2 port, signed by the platform keystore and anchored to the
/// persisted server fingerprint.
///
/// The endpoint is per-run — callers must invoke [PairingService.setEndpoint]
/// with the hub REST host:port (QR `port` / mDNS TXT `api_port` / manual
/// input) before `fetchHello`. Tests override this provider with a fake.
final pairingServiceProvider = Provider<PairingService>((ref) {
  return PairingService(
    transport: HttpPairingTransport(),
    spake2: DartSpake2Client(),
    keystore: ref.watch(keystoreProvider),
    fingerprintStore: ref.watch(fingerprintStoreProvider),
    random: Random.secure(),
  );
});
