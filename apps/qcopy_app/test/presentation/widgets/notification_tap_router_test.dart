// T-34 (AC-T34-2): file-notification taps route to the assistant page AND
// surface the payload locator (US-T06 AC2: 跳文件助手并定位).
//
// The router is mounted the way production mounts it (MaterialApp.builder
// above the Navigator, driving navigation through an injected navigator key).

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/mobile/android_notifications.dart';
import 'package:qcopy_app/core/di/broadcast_providers.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart';
import 'package:qcopy_app/presentation/shared/widgets/notification_tap_router.dart';

Future<ProviderContainer> _pumpRouter(
  WidgetTester tester,
  GlobalKey<NavigatorState> navigatorKey,
  List<NotificationTap> taps,
) async {
  final container = ProviderContainer(overrides: [
    notificationTapsProvider.overrideWith((ref) => Stream.fromIterable(taps)),
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: navigatorKey,
        routes: {
          '/': (_) => const Scaffold(body: Text('home-body')),
          '/assistant': (_) => const Scaffold(body: Text('assistant-body')),
        },
        builder: (context, child) => NotificationTapRouter(
          navigatorKey: navigatorKey,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets('a file notification tap navigates to the assistant route',
      (tester) async {
    final key = GlobalKey<NavigatorState>();

    await _pumpRouter(
      tester,
      key,
      [
        NotificationTap(
            rawPayload: jsonEncode({'kind': 'file', 'storageKey': 'k'})),
      ],
    );

    expect(find.text('assistant-body'), findsOneWidget);
  });

  testWidgets('a file tap surfaces the payload storage key as the assistant '
      'focus locator (AC-T34-2)', (tester) async {
    final key = GlobalKey<NavigatorState>();

    final container = await _pumpRouter(
      tester,
      key,
      [
        NotificationTap(
          rawPayload: jsonEncode({
            'kind': 'file',
            'storageKey': 'sha256-large-key',
          }),
        ),
      ],
    );

    expect(find.text('assistant-body'), findsOneWidget);
    expect(container.read(assistantFocusKeyProvider), 'sha256-large-key');
  });

  testWidgets('a dedup-hash locator in the payload wins over the storage key '
      '(it is the assistant row identity)', (tester) async {
    final key = GlobalKey<NavigatorState>();

    final container = await _pumpRouter(
      tester,
      key,
      [
        NotificationTap(
          rawPayload: jsonEncode({
            'kind': 'file',
            'storageKey': 'k',
            'dedupHash': 'h',
          }),
        ),
      ],
    );

    expect(container.read(assistantFocusKeyProvider), 'h');
  });

  testWidgets('a file tap without a locator navigates but leaves the focus '
      'key empty (merged summaries carry no single locator)', (tester) async {
    final key = GlobalKey<NavigatorState>();

    final container = await _pumpRouter(
      tester,
      key,
      [NotificationTap(rawPayload: jsonEncode({'kind': 'file'}))],
    );

    expect(find.text('assistant-body'), findsOneWidget);
    expect(container.read(assistantFocusKeyProvider), isNull);
  });

  testWidgets('non-file taps do not navigate', (tester) async {
    final key = GlobalKey<NavigatorState>();

    final container = await _pumpRouter(
      tester,
      key,
      [NotificationTap(rawPayload: jsonEncode({'kind': 'progress'}))],
    );

    expect(find.text('home-body'), findsOneWidget);
    expect(find.text('assistant-body'), findsNothing);
    expect(container.read(assistantFocusKeyProvider), isNull);
  });

  testWidgets('a burst of file taps stacks the assistant route exactly once',
      (tester) async {
    final key = GlobalKey<NavigatorState>();

    await _pumpRouter(
      tester,
      key,
      [
        NotificationTap(rawPayload: jsonEncode({'kind': 'file'})),
        NotificationTap(rawPayload: jsonEncode({'kind': 'file'})),
        NotificationTap(rawPayload: jsonEncode({'kind': 'file'})),
      ],
    );

    expect(find.text('assistant-body'), findsOneWidget);

    // Exactly one push → one pop returns to home. A second stacked
    // assistant route would still show assistant-body after the pop.
    key.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('home-body'), findsOneWidget);
  });

  testWidgets('an unparsable payload without a storage key does not navigate',
      (tester) async {
    final key = GlobalKey<NavigatorState>();

    await _pumpRouter(
      tester,
      key,
      [const NotificationTap(rawPayload: 'not-json')],
    );

    expect(find.text('home-body'), findsOneWidget);
  });
}
