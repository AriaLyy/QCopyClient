/// Verifies the GlitchTip integration end-to-end when a DSN is compiled in,
/// and verifies zero-config no-op behavior when it is not.
///
/// Zero-config:
///   flutter test test/core/di/error_reporting_e2e_test.dart
/// With DSN (local .env.local is gitignored):
///   flutter test test/core/di/error_reporting_e2e_test.dart \
///     --dart-define-from-file=.env.local
library;

// Asserting on SentryOptions requires reading the SDK's internal current hub.
// ignore_for_file: invalid_use_of_internal_member

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/error_reporting.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

void main() {
  test('error reporting boots only when SENTRY_DSN is configured', () async {
    await initErrorReporting();

    if (!errorReportingEnabled) {
      expect(Sentry.isEnabled, isFalse);
      return;
    }

    expect(Sentry.isEnabled, isTrue);
    final options = Sentry.currentHub.options as SentryFlutterOptions;
    expect(options.dsn, contains('issues.dddo.top/7'));
    expect(options.enableAutoSessionTracking, isFalse);
    expect(options.enableMetrics, isFalse);
    expect(options.sampleRate, 1.0);
    expect(options.tracesSampleRate, greaterThan(0));
    expect(options.tracesSampleRate, lessThanOrEqualTo(0.1));

    // Deliberately emit one error to the configured GlitchTip project.
    final eventId = await Sentry.captureException(
      Exception('QCopy client GlitchTip E2E smoke error'),
      stackTrace: StackTrace.current,
    );
    // ignore: avoid_print
    print('[glitchtip-e2e] eventId=$eventId dsn=${options.dsn}');
    expect(eventId.toString().isNotEmpty, isTrue);

    // Close flushes the pending envelope to /api/7/envelope/.
    await Sentry.close();
  });
}
