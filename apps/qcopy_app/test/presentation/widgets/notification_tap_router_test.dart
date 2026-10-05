// T-34 (AC-T34-2): file-notification taps route to the assistant page.
//
// The router is mounted the way production mounts it (MaterialApp.builder
// above the Navigator, driving navigation through an injected navigator key).
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/mobile/android_notifications.dart';
import 'package:qcopy_app/core/di/broadcast_providers.dart';
import 'package:qcopy_app/presentation/shared/widgets/notification_tap_router.dart';

Future<void> _pumpRouter(
  WidgetTester tester,
  GlobalKey<NavigatorState> navigatorKey,
  List<NotificationTap> taps,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        notificationTapsProvider
            .overrideWith((ref) => Stream.fromIterable(taps)),
      ],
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

  testWidgets('non-file taps do not navigate', (tester) async {
    final key = GlobalKey<NavigatorState>();

    await _pumpRouter(
      tester,
      key,
      [NotificationTap(rawPayload: jsonEncode({'kind': 'progress'}))],
    );

    expect(find.text('home-body'), findsOneWidget);
    expect(find.text('assistant-body'), findsNothing);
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
