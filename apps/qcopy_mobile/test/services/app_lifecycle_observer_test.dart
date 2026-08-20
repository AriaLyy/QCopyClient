// T-30 RED: tests for AppLifecycleObserver — the US-T04 foreground
// instant-read trigger.
//
// Seam under test: AppLifecycleObserver as a WidgetsBindingObserver. The
// lifecycle is driven through the widget-tester binding
// (handleAppLifecycleStateChanged) — the same dispatch path the OS uses —
// so no real app lifecycle is needed. The only collaborator, the
// ResumeClipReader, is faked (LoD: the observer depends on nothing else).
//
// Covers:
//   * AC-T30-1 — resumed triggers exactly one read; every non-resumed
//     state (paused / inactive / hidden / detached) triggers none
//     (BR-T04: foreground only, never background reads).
//   * rapid paused→resumed toggling collapses into a single in-flight read
//     (jitter guard), while a later resumed after completion reads again.
//   * AC-T30-3 (trigger half) — newItems emits only for pushed outcomes
//     (the assistant-list staggered-entrance feed); failures and duplicates
//     stay silent; a throwing reader is contained.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_mobile/domain/usecases/resume_clip_reader.dart';
import 'package:qcopy_mobile/services/app_lifecycle_observer.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Scriptable ResumeClipReader double.
class _FakeReader implements ResumeClipReader {
  int calls = 0;

  /// Result returned by readAndPush.
  ResumeReadResult result =
      const ResumeReadResult(outcome: ResumeReadOutcome.emptyClipboard);

  /// When non-null, readAndPush parks on this completer (in-flight gate).
  Completer<ResumeReadResult>? gate;

  /// When non-null, readAndPush throws (defensive containment check).
  Object? error;

  @override
  Future<ResumeReadResult> readAndPush() {
    calls++;
    final error = this.error;
    if (error != null) {
      return Future.error(error);
    }
    final gate = this.gate;
    if (gate != null) {
      return gate.future.then((_) => result);
    }
    return Future.value(result);
  }
}

const _pushedItem = RecentItem(
  dedupHash: 'hash-1',
  type: ClipItemType.text,
  payload: 'copied text',
  serverTs: 42,
  clientTs: 7,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('AC-T30-1: resumed triggers exactly one instant read',
      (tester) async {
    final reader = _FakeReader();
    final observer = AppLifecycleObserver(reader: reader);
    addTearDown(observer.dispose);

    // The initial state is resumed; go paused first so the transition
    // below is a real foreground return.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(reader.calls, 1);
  });

  testWidgets('AC-T30-1: paused state never reads (BR-T04 background rule)',
      (tester) async {
    final reader = _FakeReader();
    final observer = AppLifecycleObserver(reader: reader);
    addTearDown(observer.dispose);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));

    expect(reader.calls, 0);
  });

  testWidgets('AC-T30-1: inactive / hidden / detached never read either '
      '(only resumed starts a read)', (tester) async {
    final reader = _FakeReader();
    final observer = AppLifecycleObserver(reader: reader);
    addTearDown(observer.dispose);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.detached);
    await tester.pump();

    expect(reader.calls, 0);
  });

  testWidgets('rapid paused→resumed toggling collapses into one in-flight '
      'read (jitter guard)', (tester) async {
    final reader = _FakeReader()
      ..result = const ResumeReadResult(
        outcome: ResumeReadOutcome.pushed,
        newItem: _pushedItem,
      )
      ..gate = Completer<ResumeReadResult>();
    final observer = AppLifecycleObserver(reader: reader);
    addTearDown(observer.dispose);

    // Bursts of transitions while the first read is still in flight.
    for (var i = 0; i < 5; i++) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    await tester.pump();

    expect(reader.calls, 1); // collapsed: one read for the whole burst

    reader.gate!.complete(reader.result);
    await tester.pump();
    expect(reader.calls, 1); // still one after completion
  });

  testWidgets('a later resumed after the previous read completed reads '
      'again (every foreground return reads)', (tester) async {
    final reader = _FakeReader();
    final observer = AppLifecycleObserver(reader: reader);
    addTearDown(observer.dispose);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(reader.calls, 2);
  });

  group('result streams', () {
    testWidgets('reads publishes every completed attempt outcome',
        (tester) async {
      final reader = _FakeReader()
        ..result = const ResumeReadResult(outcome: ResumeReadOutcome.duplicate);
      final observer = AppLifecycleObserver(reader: reader);
      addTearDown(observer.dispose);
      final outcomes = <ResumeReadOutcome>[];
      observer.reads.listen((r) => outcomes.add(r.outcome));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      expect(outcomes, [ResumeReadOutcome.duplicate]);
    });

    testWidgets('AC-T30-3: newItems emits the inserted item for a pushed '
        'outcome (staggered-entrance feed, A10)', (tester) async {
      final reader = _FakeReader()
        ..result = const ResumeReadResult(
          outcome: ResumeReadOutcome.pushed,
          newItem: _pushedItem,
        );
      final observer = AppLifecycleObserver(reader: reader);
      addTearDown(observer.dispose);
      final emitted = <RecentItem>[];
      observer.newItems.listen(emitted.add);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      expect(emitted, [_pushedItem]);
    });

    testWidgets('newItems stays silent for duplicates and empty reads '
        '(nothing to animate)', (tester) async {
      final reader = _FakeReader()
        ..result =
            const ResumeReadResult(outcome: ResumeReadOutcome.duplicate);
      final observer = AppLifecycleObserver(reader: reader);
      addTearDown(observer.dispose);
      final emitted = <RecentItem>[];
      observer.newItems.listen(emitted.add);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      expect(emitted, isEmpty);
    });

    testWidgets('a throwing reader is contained: no crash, no emission',
        (tester) async {
      final reader = _FakeReader()..error = StateError('boom');
      final observer = AppLifecycleObserver(reader: reader);
      addTearDown(observer.dispose);
      final emitted = <RecentItem>[];
      observer.newItems.listen(emitted.add);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      expect(reader.calls, 1);
      expect(emitted, isEmpty);
      // The observer stays armed for the next resume.
      reader.error = null;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(reader.calls, 2);
    });

    testWidgets('after dispose the observer reads nothing on resumed',
        (tester) async {
      final reader = _FakeReader();
      AppLifecycleObserver(reader: reader).dispose();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      expect(reader.calls, 0);
    });
  });
}
