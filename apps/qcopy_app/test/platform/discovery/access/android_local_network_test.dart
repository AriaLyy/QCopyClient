// AndroidLocalNetworkAccess — the local-network protection gate.
//
// The rule this pins down: enforcement follows the DEVICE, not the app's
// target sdk. The old targetSdk-keyed rule was falsified in the field on
// 2026-12-06: a MIUI aurora / Android 17 (SDK 37) device blocks every LAN
// socket of a targetSdk-35 build (`granted=false`, logcat
// `AppOps … op=ACCESS_LOCAL_NETWORK` rejections) while the Dart side
// believed itself granted — the session then spanned reconnect timeouts
// forever. The Kotlin arm answers the OS's ACTUAL grant state from device
// SDK 36 up; Dart must trust it there and stay granted below it (where the
// OS genuinely does not enforce, and a prompt would be pure noise).
// Status and request stay separate so a background scan can never raise a
// dialog.
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/discovery/access/android_local_network.dart';
import 'package:qcopy_app/platform/discovery/local_network_access.dart';

const MethodChannel _channel =
    MethodChannel('dev.qcopy.qcopy_app/local_network');

/// Scriptable Kotlin side.
class _FakeAndroid {
  _FakeAndroid({
    required this.deviceSdk,
    this.targetSdk = 35,
    this.granted = false,
    this.rationale = true,
    this.willGrant,
  });

  final int deviceSdk;
  final int targetSdk;
  bool granted;
  final bool rationale;
  final bool? willGrant;

  final List<String> calls = [];

  void install() {
    _messenger().setMockMethodCallHandler(_channel, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'getStatus':
          return <String, Object?>{
            'targetSdk': targetSdk,
            'deviceSdk': deviceSdk,
            'granted': granted,
            'rationale': rationale,
          };
        case 'request':
          if (willGrant != null) granted = willGrant!;
          return granted;
      }
      return null;
    });
  }
}

TestDefaultBinaryMessenger _messenger() => TestWidgetsFlutterBinding
    .ensureInitialized()
    .defaultBinaryMessenger;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const access = AndroidLocalNetworkAccess();

  setUp(() => _messenger().setMockMethodCallHandler(_channel, null));

  test('device below the enforcement line: granted, nothing is asked',
      () async {
    // An OS that does not enforce local-network protection (Android < 16)
    // reports "not granted" for the never-requested permission; trusting it
    // there would dead-lock every LAN socket behind a pointless prompt.
    final android = _FakeAndroid(deviceSdk: 31, granted: false)..install();

    expect(await access.status(), LanAccess.granted);
    expect(await access.request(), LanAccess.granted);
    expect(android.calls, ['getStatus', 'getStatus']);
  });

  test('device enforces (36+) and already granted: no prompt', () async {
    final android = _FakeAndroid(deviceSdk: 36, granted: true)..install();

    expect(await access.status(), LanAccess.granted);
    expect(android.calls, ['getStatus']);
  });

  test('a targetSdk-35 build on an enforcing device must still ask',
      () async {
    // The field case: device SDK 37, app targetSdk 35 — the OS blocks LAN
    // access, so the old "targetSdk < 37 ⇒ granted" rule silently strangled
    // the session. Status must report the real denial and request must ask.
    final android = _FakeAndroid(
        deviceSdk: 37, targetSdk: 35, granted: false, willGrant: true)
      ..install();

    expect(await access.status(), LanAccess.denied);
    expect(await access.request(), LanAccess.granted);
    expect(android.calls, ['getStatus', 'getStatus', 'request']);
  });

  test('device 36+, denied but askable: request grants it', () async {
    final android = _FakeAndroid(
        deviceSdk: 36, granted: false, willGrant: true, rationale: true)
      ..install();

    expect(await access.status(), LanAccess.denied);
    expect(await access.request(), LanAccess.granted);
    // The test's status() read, then request() re-checks status and only then
    // raises the prompt — a granted result needs no further re-read.
    expect(android.calls, ['getStatus', 'getStatus', 'request']);
  });

  test('first-run device (rationale=false before any ask) stays askable',
      () async {
    // Field case 2026-12-06: Android reports rationale=false BEFORE the
    // first request ever happens — it is the initial state, not a "won't
    // ask again" verdict. Treating it as permanent skipped the dialog
    // entirely and dead-ended pairing on an unpaired Android 17 device.
    final android =
        _FakeAndroid(deviceSdk: 36, granted: false, rationale: false)
          ..install();

    expect(await access.status(), LanAccess.denied);
    expect(android.calls, ['getStatus']);
  });

  test('a rejected request with rationale gone: permanentlyDenied', () async {
    // Only AFTER a real request came back denied and the rationale flag is
    // still false may the seam conclude the system will never prompt.
    final android = _FakeAndroid(
        deviceSdk: 36, granted: false, rationale: false, willGrant: false)
      ..install();

    expect(await access.request(), LanAccess.permanentlyDenied);
    expect(android.calls, ['getStatus', 'request', 'getStatus']);
  });

  test('a rejected request with rationale available: denied, askable',
      () async {
    final android = _FakeAndroid(
        deviceSdk: 36, granted: false, rationale: true, willGrant: false)
      ..install();

    expect(await access.request(), LanAccess.denied);
    expect(android.calls, ['getStatus', 'request', 'getStatus']);
  });

  test('a host without the Kotlin channel never blocks discovery', () async {
    // No mock handler installed: MissingPluginException.
    expect(await access.status(), LanAccess.granted);
  });

  test('a native side without deviceSdk (old build) stays permissive',
      () async {
    // The Dart arm must not invent enforcement the native side never
    // reported — a missing deviceSdk (older MainActivity in a hot-swap, a
    // stripped test double) means "cannot know", and the seam's rule is to
    // fail open.
    _FakeAndroid(deviceSdk: -1, granted: false).install();

    expect(await access.status(), LanAccess.granted);
  });

  test('desktop hosts have nothing to ask', () async {
    const none = AlwaysGrantedLocalNetwork();
    expect(await none.status(), LanAccess.granted);
    expect(await none.request(), LanAccess.granted);
  });
}
