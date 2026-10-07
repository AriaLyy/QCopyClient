/// Central error logging for the pairing/connect pipeline (T-107 follow-up).
///
/// Every swallowed failure on the connect/pair path prints here so the
/// console always shows WHY a surface failed (user-visible copy alone loses
/// the root cause). Uses [debugPrint] — visible in `flutter run` and in
/// release logs via `flutter logs`.
library;

import 'package:flutter/foundation.dart';

/// Prints a pipeline error with a stable `[qcopy]` prefix.
void logPipelineError(String site, Object error, [StackTrace? stack]) {
  debugPrint('[qcopy][$site] ${error.runtimeType}: $error');
  if (stack != null) debugPrintStack(stackTrace: stack, maxFrames: 12);
}
