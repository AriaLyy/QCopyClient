// /revoked redirect policy (US-T08 AC8/AC9, BR-T08) — unit gates for
// [revokedRedirectFor], the pure decision the app shell routes on.
//
// 2026-11-29: the rebuild-replay gates exist because Riverpod hands a
// StreamProvider's listeners the PREVIOUS event inside the new loading state
// when the provider rebuilds after a dependency change
// (`StreamProviderElement.create` → `asyncTransition(AsyncLoading(),
// seamless: false)`). Re-arming the session (pairing-done, revoked-page
// 重试连接) rebuilds it, so the last SessionRevoked replays — and acting on
// that history bounced a freshly restored device straight back to /revoked.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/router/app.dart' show revokedRedirectFor;
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/services/sync_session.dart';

const _revoked = SessionRevoked(
  source: SessionRevocationSource.kicked,
  reason: 'revoked',
);
const _keyLost = SessionKeyUnavailable(message: 'private key unavailable');
const _fingerprint = SessionFingerprintMismatch(detail: 'hub cert changed');

void main() {
  group('a NEW terminal verdict redirects', () {
    test('SessionRevoked on an ordinary surface routes on that event', () {
      final event = revokedRedirectFor(
        AsyncData<SessionEvent>(_revoked),
        topRouteName: Routes.assistant,
      );

      expect(event, same(_revoked));
    });

    test('SessionKeyUnavailable routes too (AC9)', () {
      final event = revokedRedirectFor(
        AsyncData<SessionEvent>(_keyLost),
        topRouteName: Routes.settings,
      );

      expect(event, same(_keyLost));
    });
  });

  group('nothing to route on', () {
    test('a fingerprint mismatch stays on the settings banner (UI §6.4)', () {
      expect(
        revokedRedirectFor(
          AsyncData<SessionEvent>(_fingerprint),
          topRouteName: Routes.assistant,
        ),
        isNull,
      );
    });

    test('a state that carries no event never routes', () {
      expect(
        revokedRedirectFor(
          AsyncLoading<SessionEvent>(),
          topRouteName: Routes.assistant,
        ),
        isNull,
      );
      expect(
        revokedRedirectFor(
          AsyncError<SessionEvent>(StateError('stream failed'), StackTrace.empty),
          topRouteName: Routes.assistant,
        ),
        isNull,
      );
    });
  });

  group('pairing surfaces suppress the redirect', () {
    // Gate / revoked / guide already handle the event — never stack a second
    // /revoked (#7).
    for (final surface in [Routes.boot, Routes.revoked, Routes.pairingGuide]) {
      test('a real SessionRevoked on $surface is not re-pushed', () {
        expect(
          revokedRedirectFor(
            AsyncData<SessionEvent>(_revoked),
            topRouteName: surface,
          ),
          isNull,
        );
      });
    }
  });

  group('rebuild replay is history, not a verdict', () {
    test('the previous SessionRevoked replayed after a dependency change '
        '(seamless: false) never routes', () {
      // Exactly the state Riverpod hands listeners when the session provider
      // rebuilds because its config dependency changed.
      final replay = AsyncLoading<SessionEvent>()
          .copyWithPrevious(AsyncData<SessionEvent>(_revoked), isRefresh: false);

      // Precondition: the stale verdict IS visible to a value-only reader.
      expect(replay.valueOrNull, same(_revoked));
      expect(replay.isLoading, isTrue);

      expect(
        revokedRedirectFor(replay, topRouteName: Routes.assistant),
        isNull,
        reason: 'a re-armed device must not bounce back to /revoked on its '
            'own history',
      );
    });

    test('the previous SessionKeyUnavailable replayed on a seamless refresh '
        'never routes either', () {
      final replay = AsyncLoading<SessionEvent>()
          .copyWithPrevious(AsyncData<SessionEvent>(_keyLost), isRefresh: true);

      expect(replay.valueOrNull, same(_keyLost));
      expect(replay.isLoading, isTrue);

      expect(
        revokedRedirectFor(replay, topRouteName: Routes.assistant),
        isNull,
      );
    });
  });
}
