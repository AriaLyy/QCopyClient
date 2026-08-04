// T-08 RED: Heartbeat tests. Contract §2.3 / assumption A9 / AC-T08-2.
//
// Seam under test: Heartbeat timing engine (start/onPong/stop). We drive the
// fake clock with fakeAsync to assert PING cadence (30s) and the 3-miss
// disconnect (90s) without real wall-clock time.
//
// AC-T08-2: PING/PONG 30s; 3 consecutive unanswered PINGs (90s) => disconnect.
import 'package:fake_async/fake_async.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  group('Heartbeat', () {
    // ── AC-T08-2: PING cadence ───────────────────────────────────────────

    test(
      'AC-T08-2: a PING is sent every 30s; no timeout before 3 misses',
      () {
        fakeAsync((async) {
          final pings = <MessageEnvelope>[];
          var timeouts = 0;
          final hb = Heartbeat();
          hb.start(
            sendPing: pings.add,
            onTimeout: () => timeouts++,
          );

          // t = 30s: first PING, 1 unanswered.
          async.elapse(const Duration(seconds: 30));
          expect(pings, hasLength(1));
          expect(pings.first.type, MessageType.ping);
          expect(pings.first.proto, 'v1');
          expect(pings.first.payload, isA<PingPongPayload>());
          expect(timeouts, 0);

          // t = 60s: second PING, 2 unanswered.
          async.elapse(const Duration(seconds: 30));
          expect(pings, hasLength(2));
          expect(timeouts, 0);

          // t = 90s: third PING, 3 unanswered => timeout fires exactly once.
          async.elapse(const Duration(seconds: 30));
          expect(pings, hasLength(3));
          expect(timeouts, 1);
        });
      },
    );

    test('AC-T08-2: timeout fires at exactly 90s (3 * 30s) with no PONG', () {
      fakeAsync((async) {
        final pings = <MessageEnvelope>[];
        var timeouts = 0;
        final hb = Heartbeat();
        hb.start(sendPing: pings.add, onTimeout: () => timeouts++);

        async.elapse(const Duration(seconds: 89));
        expect(timeouts, 0, reason: 'must not time out before 90s');

        async.elapse(const Duration(seconds: 1)); // total 90s
        expect(timeouts, 1, reason: '3rd unanswered PING at 90s triggers timeout');
        expect(pings, hasLength(3));
      });
    });

    test('AC-T08-2: PONG resets the missed counter (no false disconnect)', () {
      fakeAsync((async) {
        final pings = <MessageEnvelope>[];
        var timeouts = 0;
        final hb = Heartbeat();
        hb.start(sendPing: pings.add, onTimeout: () => timeouts++);

        // t = 30s: PING #1 unanswered.
        async.elapse(const Duration(seconds: 30));
        expect(pings, hasLength(1));

        // Server responds before the second PING.
        hb.onPong();

        // t = 60s: PING #2 — missed counter reset, still 1 unanswered.
        async.elapse(const Duration(seconds: 30));
        expect(pings, hasLength(2));
        expect(timeouts, 0);

        // PONG for #2.
        hb.onPong();
        async.elapse(const Duration(seconds: 30)); // t = 90s, PING #3
        expect(pings, hasLength(3));
        expect(timeouts, 0, reason: 'each PONG reset the window');
      });
    });

    test(
      'AC-T08-2: timeout after exactly 3 consecutive misses even if earlier '
      'PONGs arrived',
      () {
        fakeAsync((async) {
          final pings = <MessageEnvelope>[];
          var timeouts = 0;
          final hb = Heartbeat();
          hb.start(sendPing: pings.add, onTimeout: () => timeouts++);

          // Healthy for two cycles.
          async.elapse(const Duration(seconds: 30));
          hb.onPong();
          async.elapse(const Duration(seconds: 30));
          hb.onPong();
          expect(timeouts, 0);

          // Now server goes silent: 3 unanswered PINGs.
          async.elapse(const Duration(seconds: 30)); // miss 1
          async.elapse(const Duration(seconds: 30)); // miss 2
          async.elapse(const Duration(seconds: 30)); // miss 3 => timeout
          expect(timeouts, 1);
        });
      },
    );

    // ── Lifecycle ────────────────────────────────────────────────────────

    test('stop cancels all timers — no further PINGs after stop', () {
      fakeAsync((async) {
        final pings = <MessageEnvelope>[];
        var timeouts = 0;
        final hb = Heartbeat();
        hb.start(sendPing: pings.add, onTimeout: () => timeouts++);

        async.elapse(const Duration(seconds: 30));
        expect(pings, hasLength(1));

        hb.stop();
        async.elapse(const Duration(minutes: 10));
        expect(pings, hasLength(1), reason: 'no PINGs after stop');
        expect(timeouts, 0);
      });
    });

    test('start is idempotent — calling twice does not double-fire PINGs', () {
      fakeAsync((async) {
        final pings = <MessageEnvelope>[];
        final hb = Heartbeat();
        hb.start(sendPing: pings.add, onTimeout: () {});
        hb.start(sendPing: pings.add, onTimeout: () {});

        async.elapse(const Duration(seconds: 30));
        expect(pings, hasLength(1), reason: 'only one periodic timer active');
      });
    });

    test('onPong before any PING is a safe no-op', () {
      fakeAsync((async) {
        final pings = <MessageEnvelope>[];
        var timeouts = 0;
        final hb = Heartbeat();
        hb.start(sendPing: pings.add, onTimeout: () => timeouts++);
        hb.onPong(); // spurious PONG
        async.elapse(const Duration(seconds: 30));
        expect(pings, hasLength(1));
        expect(timeouts, 0);
      });
    });

    // ── Configurability ──────────────────────────────────────────────────

    test('custom interval and maxMissed are honored', () {
      fakeAsync((async) {
        final pings = <MessageEnvelope>[];
        var timeouts = 0;
        final hb = Heartbeat(
          interval: const Duration(seconds: 10),
          maxMissed: 2,
        );
        hb.start(sendPing: pings.add, onTimeout: () => timeouts++);

        async.elapse(const Duration(seconds: 10));
        expect(pings, hasLength(1));
        async.elapse(const Duration(seconds: 10));
        expect(pings, hasLength(2));
        expect(timeouts, 1, reason: '2 misses with maxMissed=2');
      });
    });

    test('PING envelope has a unique msg_id per send', () {
      fakeAsync((async) {
        final pings = <MessageEnvelope>[];
        final hb = Heartbeat();
        hb.start(sendPing: pings.add, onTimeout: () {});
        async.elapse(const Duration(seconds: 90));
        final ids = pings.map((m) => m.msgId).toSet();
        expect(ids.length, pings.length, reason: 'msg_ids must be unique');
      });
    });
  });
}
