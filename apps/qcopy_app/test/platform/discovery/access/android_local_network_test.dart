// AndroidLocalNetworkAccess — the local-network protection gate.
//
// The rule this pins down: enforcement follows the app's TARGET sdk, not the
// device's. Below 37 Android grants LAN access implicitly through INTERNET and
// a permission request returns denied without ever showing a dialog, so asking
// there is a bug, not a safety measure. Status and request stay separate so a
// background scan can never raise a dialog.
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
    required this.targetSdk,
    this.granted = false,
    this.rationale = true,
    this.willGrant,
  });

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
            'deviceSdk': 36,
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

  test('target SDK below the enforcement line: granted, nothing is asked',
      () async {
    final android = _FakeAndroid(targetSdk: 35)..install();

    expect(await access.status(), LanAccess.granted);
    expect(await access.request(), LanAccess.granted);
    expect(android.calls, ['getStatus', 'getStatus']);
  });

  test('target 37 and already granted: no prompt', () async {
    final android = _FakeAndroid(targetSdk: 37, granted: true)..install();

    expect(await access.status(), LanAccess.granted);
    expect(android.calls, ['getStatus']);
  });

  test('target 37, denied but askable: request grants it', () async {
    final android = _FakeAndroid(
        targetSdk: 37, granted: false, willGrant: true, rationale: true)
      ..install();

    expect(await access.status(), LanAccess.denied);
    expect(await access.request(), LanAccess.granted);
    // The test's status() read, then request() re-checks status and only then
    // raises the prompt — a granted result needs no further re-read.
    expect(android.calls, ['getStatus', 'getStatus', 'request']);
  });

  test('target 37, denied with no rationale left: never re-asks', () async {
    final android = _FakeAndroid(
        targetSdk: 37, granted: false, rationale: false, willGrant: false)
      ..install();

    expect(await access.status(), LanAccess.permanentlyDenied);
    expect(await access.request(), LanAccess.permanentlyDenied);
    expect(android.calls, ['getStatus', 'getStatus']);
  });

  test('a host without the Kotlin channel never blocks discovery', () async {
    // No mock handler installed: MissingPluginException.
    expect(await access.status(), LanAccess.granted);
  });

  test('desktop hosts have nothing to ask', () async {
    const none = AlwaysGrantedLocalNetwork();
    expect(await none.status(), LanAccess.granted);
    expect(await none.request(), LanAccess.granted);
  });
}
