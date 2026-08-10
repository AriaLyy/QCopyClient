// T-18: contract tests for NotificationInterface — the platform-agnostic
// system-notification boundary (DIP).
//
// This file verifies the interface shape is usable as intended: a concrete
// double can implement it, and the two methods (notifyFile / cancelAll) are
// callable with the expected named parameters. Platform implementations in
// the app package (MacosNotification) are tested separately.
import 'package:test/test.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  group('NotificationInterface', () {
    test('can be implemented by a concrete class', () {
      final impl = _ConcreteNotification();
      expect(impl, isA<NotificationInterface>());
    });

    test('notifyFile accepts title, body, and optional storageKey', () async {
      final impl = _ConcreteNotification();
      await impl.notifyFile(title: 'T', body: 'B', storageKey: 'key');
      expect(impl.calls, hasLength(1));
      expect(impl.calls.single.title, 'T');
      expect(impl.calls.single.body, 'B');
      expect(impl.calls.single.storageKey, 'key');
    });

    test('notifyFile storageKey is optional', () async {
      final impl = _ConcreteNotification();
      await impl.notifyFile(title: 'T', body: 'B');
      expect(impl.calls.single.storageKey, isNull);
    });

    test('cancelAll is callable and returns a future', () async {
      final impl = _ConcreteNotification();
      await impl.cancelAll();
      expect(impl.cancelAllCount, 1);
    });
  });
}

class _NotificationCall {
  const _NotificationCall({
    required this.title,
    required this.body,
    this.storageKey,
  });

  final String title;
  final String body;
  final String? storageKey;
}

class _ConcreteNotification implements NotificationInterface {
  final List<_NotificationCall> calls = [];
  int cancelAllCount = 0;

  @override
  Future<void> notifyFile({
    required String title,
    required String body,
    String? storageKey,
  }) async {
    calls.add(_NotificationCall(
      title: title,
      body: body,
      storageKey: storageKey,
    ));
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCount++;
  }
}
