/// GlitchTip (Sentry protocol) error reporting for the QCopy client.
///
/// Zero-config / zero-overhead: the DSN comes from the compile-time
/// `SENTRY_DSN` define (`--dart-define=SENTRY_DSN=...` or
/// `--dart-define-from-file=.env.local`). When it is absent or blank,
/// [initErrorReporting] returns without initializing the SDK at all, so
/// normal and offline launches keep their existing behavior.
library;

import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

const String _kDsnFromEnvironment = String.fromEnvironment('SENTRY_DSN');
const String _kEnvironmentFromEnvironment =
    String.fromEnvironment('SENTRY_ENVIRONMENT');
const String _kReleaseFromEnvironment =
    String.fromEnvironment('SENTRY_RELEASE');

/// True when a non-blank DSN was compiled into this build.
bool get errorReportingEnabled => _kDsnFromEnvironment.trim().isNotEmpty;

/// Initializes Sentry SDK against the self-hosted GlitchTip instance.
///
/// No-op unless `SENTRY_DSN` is defined and non-blank. GlitchTip does not
/// support sessions, Session Replay or Sentry Metrics, so those are disabled.
Future<void> initErrorReporting() async {
  final dsn = _kDsnFromEnvironment.trim();
  if (dsn.isEmpty) return;

  await SentryFlutter.init(
    (options) {
      options.dsn = dsn;
      options.environment = _kEnvironmentFromEnvironment.trim().isNotEmpty
          ? _kEnvironmentFromEnvironment.trim()
          : (kDebugMode ? 'development' : 'production');
      // Leave unset unless explicitly provided: sentry_flutter's
      // LoadReleaseIntegration derives `<app>@<version>+<build>` automatically.
      final release = _kReleaseFromEnvironment.trim();
      if (release.isNotEmpty) options.release = release;

      options.sampleRate = 1.0;
      options.tracesSampleRate = 0.05;

      // GlitchTip limitations: no sessions, replay, or Sentry Metrics.
      options.enableAutoSessionTracking = false;
      options.enableWatchdogTerminationTracking = false;
      options.replay.sessionSampleRate = 0;
      options.replay.onErrorSampleRate = 0;
      options.enableMetrics = false;
      options.enableLogs = false;
    },
  );
}

/// Forwards a swallowed pipeline error to GlitchTip when reporting is enabled.
Future<void> captureReportingError(Object error, [StackTrace? stackTrace]) async {
  if (!errorReportingEnabled) return;
  await Sentry.captureException(error, stackTrace: stackTrace);
}

/// Flushes pending envelopes and closes the SDK.
Future<void> closeErrorReporting() async {
  if (errorReportingEnabled) await Sentry.close();
}
