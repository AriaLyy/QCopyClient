import 'dart:async';

import 'package:flutter/services.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/mobile/widget_bridge.dart';

/// Gated tests for the home_widget bridge adapter (T-2, issue #112).
///
/// The adapter is the ONLY place that touches the home_widget plugin API;
/// these tests pin the plugin contract it relies on (channel `home_widget`,
/// method names, argument shapes — verified against home_widget 0.10.0
/// sources) so a plugin upgrade that breaks the seam fails HERE first.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('home_widget');
  final calls = <MethodCall>[];
  FutureOr<dynamic> Function(MethodCall)? handler;

  setUp(() {
    calls.clear();
    handler = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          final result = handler?.call(call);
          return result is Future ? await result : result;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('HomeWidgetGateway.save', () {
    test('writes the snapshot JSON under the contract key', () async {
      handler = (_) => true;

      final ok = await HomeWidgetGateway().save('{"schema":1}');

      expect(ok, isTrue);
      expect(calls, hasLength(1));
      expect(calls.single.method, 'saveWidgetData');
      expect(calls.single.arguments['id'], kWidgetSnapshotKey);
      expect(kWidgetSnapshotKey, 'widget_snapshot');
      expect(calls.single.arguments['data'], '{"schema":1}');
    });

    test('maps a null platform answer to false', () async {
      handler = (_) => null;
      expect(await HomeWidgetGateway().save('{}'), isFalse);
    });

    test('propagates a plugin error as a thrown failure', () async {
      handler = (_) => throw PlatformException(code: 'boom');
      await expectLater(
        HomeWidgetGateway().save('{}'),
        throwsA(isA<PlatformException>()),
      );
    });
  });

  group('HomeWidgetGateway.refresh', () {
    test('pokes both widget providers by qualified name', () async {
      handler = (_) => true;

      final ok = await HomeWidgetGateway().refresh();

      expect(ok, isTrue);
      expect(calls, hasLength(2));
      expect(
        calls.map((c) => c.method),
        everyElement('updateWidget'),
      );
      expect(
        calls.map((c) => c.arguments['qualifiedAndroidName']),
        {kListWidgetProviderName, kHybridWidgetProviderName},
      );
    });

    test('is false when either provider fails to update', () async {
      var n = 0;
      handler = (_) => ++n == 1;
      expect(await HomeWidgetGateway().refresh(), isFalse);
    });
  });
}
