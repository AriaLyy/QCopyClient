// WidgetPinner — the Dart half of the in-app "pin widget to home screen"
// feature (settings → 桌面小组件). Contract:
//   - `pin` invokes the platform channel with method `pin` and the provider
//     qualified name of the chosen widget (the Kotlin whitelist key).
//   - returns whatever the platform answers (true = the system pin dialog
//     was raised).
//   - ANY failure (unsupported launcher, MissingPluginException on non-
//     Android hosts, platform exception) collapses to `false` — the caller
//     shows the manual-add guidance and must never see an exception.
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/mobile/widget_bridge.dart';
import 'package:qcopy_app/platform/mobile/widget_pinner.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('dev.qcopy.qcopy_app/widget_pinner');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('pin(list) invokes the channel with the W1 provider name and returns '
      'true when the platform raised the dialog', () async {
    Object? receivedMethod;
    Object? receivedProvider;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      receivedMethod = call.method;
      receivedProvider = call.arguments['provider'];
      return true;
    });

    final requested = await const WidgetPinner().pin(WidgetPinTarget.list);

    expect(requested, isTrue);
    expect(receivedMethod, 'pin');
    expect(receivedProvider, kListWidgetProviderName);
  });

  test('pin(hybrid) sends the W2 provider name; a platform `false` '
      '(unsupported launcher) collapses to false', () async {
    Object? receivedProvider;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      receivedProvider = call.arguments['provider'];
      return false;
    });

    final requested = await const WidgetPinner().pin(WidgetPinTarget.hybrid);

    expect(requested, isFalse);
    expect(receivedProvider, kHybridWidgetProviderName);
  });

  test('MissingPluginException (non-Android host) collapses to false',
      () async {
    // No mock handler registered → the real messenger answers with a
    // MissingPluginException on the test host.
    final requested = await const WidgetPinner().pin(WidgetPinTarget.list);

    expect(requested, isFalse);
  });

  test('PlatformException collapses to false, never propagates', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'blocked', message: 'launcher refused');
    });

    final requested = await const WidgetPinner().pin(WidgetPinTarget.list);

    expect(requested, isFalse);
  });
}
