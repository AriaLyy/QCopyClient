import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/mobile/widget_bridge.dart';
import 'package:qcopy_app/platform/mobile/widget_snapshot.dart';
import 'package:qcopy_app/services/widget_snapshot_writer.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Gated tests for the widget snapshot writer (T-2, issue #112).
///
/// Contract under test (arch §3.3 / PRD P1-3, P1-1): a save failure keeps
/// the previous snapshot (no refresh follows), a refresh failure is
/// swallowed, the writer NEVER throws to its caller, and log lines never
/// carry clip content.

class _FakeGateway implements WidgetGateway {
  _FakeGateway({this.saveError, this.saveAnswer = true, this.refreshError});

  final Object? saveError;
  final bool saveAnswer;
  final Object? refreshError;

  final saves = <String>[];
  var refreshCount = 0;

  @override
  Future<bool> save(String snapshotJson) async {
    if (saveError != null) throw saveError!;
    saves.add(snapshotJson);
    return saveAnswer;
  }

  @override
  Future<bool> refresh() async {
    refreshCount += 1;
    if (refreshError != null) throw refreshError!;
    return true;
  }
}

WidgetSnapshot _snapshot(String content) => WidgetSnapshotComposer.compose(
  items: [
    RecentItem(
      dedupHash: 'a' * 64,
      type: ClipItemType.text,
      serverTs: 1,
      clientTs: 1,
      payload: content,
    ),
  ],
  paired: true,
  connection: WidgetConnection.online,
);

void main() {
  group('WidgetSnapshotWriter.write', () {
    test('saves then refreshes on the happy path', () async {
      final gateway = _FakeGateway();
      final outcome = await WidgetSnapshotWriter(gateway: gateway).write(
        _snapshot('hello'),
      );

      expect(outcome.saved, isTrue);
      expect(outcome.refreshed, isTrue);
      expect(gateway.saves, hasLength(1));
      expect(gateway.saves.single, contains('"text":"hello"'));
    });

    test('a save failure keeps the old snapshot and skips refresh', () async {
      final gateway = _FakeGateway(saveError: Exception('disk full'));
      final lines = <String>[];

      final outcome = await WidgetSnapshotWriter(
        gateway: gateway,
        log:(site, message) => lines.add('$site $message'),
      ).write(_snapshot('secret-content'));

      expect(outcome.saved, isFalse);
      expect(outcome.refreshed, isFalse);
      expect(gateway.refreshCount, 0);
      // PRD P1-3: the failure is logged, never thrown.
    });

    test('a save answered false is a failure, not a success', () async {
      final gateway = _FakeGateway(saveAnswer: false);
      final outcome = await WidgetSnapshotWriter(gateway: gateway).write(
        _snapshot('x'),
      );
      expect(outcome.saved, isFalse);
      expect(gateway.refreshCount, 0);
    });

    test('a refresh failure is swallowed after a successful save', () async {
      final gateway = _FakeGateway(refreshError: Exception('engine gone'));
      final outcome = await WidgetSnapshotWriter(gateway: gateway).write(
        _snapshot('x'),
      );

      expect(outcome.saved, isTrue);
      expect(outcome.refreshed, isFalse);
      // The snapshot IS persisted; the next system-driven onUpdate still
      // renders it (arch §3.3).
    });

    test('log lines never carry clip content (PRD P1-1)', () async {
      final gateway = _FakeGateway(refreshError: Exception('x'));
      final lines = <String>[];
      await WidgetSnapshotWriter(
        gateway: gateway,
        log: (site, message) => lines.add('$site $message'),
      ).write(_snapshot('TOPSECRET-clipboard-body'));

      for (final line in lines) {
        expect(line.contains('TOPSECRET-clipboard-body'), isFalse,
            reason: 'log line leaked content: $line');
      }
      expect(lines, isNotEmpty, reason: 'failures must be logged');
    });
  });
}
