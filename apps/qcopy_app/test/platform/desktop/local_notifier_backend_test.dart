// T-45: local_notifier backend — id allocation, click bridging, cancel-all.
//
// Real Toasts are not posted in `flutter test`: the injected factory returns
// recording LocalNotification subclasses whose show()/close() never touch the
// platform channel. Clicks are simulated by invoking the bridged onClick.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_notifier/local_notifier.dart';
import 'package:qcopy_app/platform/desktop/local_notifier_backend.dart';

class _RecordingNotification extends LocalNotification {
  _RecordingNotification(this.id, String identifier, String title)
      : super(title: title) {
    this.identifier = identifier;
  }

  final int id;
  final List<String> calls = [];

  @override
  Future<void> show() async {
    calls.add('show');
  }

  @override
  Future<void> close() async {
    calls.add('close');
  }
}

class _BrokenNotification extends _RecordingNotification {
  _BrokenNotification(super.id, super.identifier, super.title);

  @override
  Future<void> close() async {
    throw StateError('already dismissed');
  }
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    // The first LocalNotification wires LocalNotifier.instance's handler;
    // mock the channel so the assertion-enabled test binding allows it.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('local_notifier'),
      (call) async => null,
    );
  });

  group('LocalNotifierBackend (AC-T45-1/2/3)', () {
    late LocalNotifierBackend backend;
    late List<_RecordingNotification> created;

    setUp(() {
      created = [];
      backend = LocalNotifierBackend(factory: (identifier, title, body) {
        final n = _RecordingNotification(created.length, identifier, title);
        created.add(n);
        return n;
      });
    });

    test('requestAuthorization resolves true (no Windows prompt API)',
        () async {
      expect(await backend.requestAuthorization(), isTrue);
    });

    test('showNotification allocates increasing ids and shows Toasts',
        () async {
      final first = await backend.showNotification(title: 't', body: 'b');
      final second = await backend.showNotification(
        title: 't2',
        body: 'b2',
        storageKey: 'storage_key_1',
      );

      expect(first, 0);
      expect(second, 1);
      expect(created[0].identifier, 'qcopy-0');
      expect(created[1].identifier, 'qcopy-1');
      expect(created[0].calls, ['show']);
      expect(created[1].calls, ['show']);
    });

    test('click bridges to activations with the allocated id', () async {
      final seen = <int>[];
      final sub = backend.activations.listen(seen.add);

      await backend.showNotification(title: 'a', body: 'b');
      created[0].onClick!();
      await pumpEventQueue();

      expect(seen, [0]);
      await sub.cancel();
    });

    test('cancelAllNotifications closes every active Toast and clears',
        () async {
      await backend.showNotification(title: 'a', body: 'b');
      await backend.showNotification(title: 'c', body: 'd');

      await backend.cancelAllNotifications();

      expect(created[0].calls, ['show', 'close']);
      expect(created[1].calls, ['show', 'close']);
    });

    test('cancelAllNotifications tolerates already-dismissed toasts',
        () async {
      await backend.showNotification(title: 'a', body: 'b');
      // Simulate a toast whose close throws (already dismissed by the user).
      created[0] = _BrokenNotification(0, 'qcopy-0', 'a');

      await backend.cancelAllNotifications();
    });
  });
}
