/// Central logging for the pairing/connect/startup pipeline (T-107 follow-up).
///
/// Every swallowed failure on the core path prints here, and every positive
/// step prints too, so a hung or degraded flow always shows the last
/// completed stage. Output goes to BOTH the console ([debugPrint], visible in
/// `flutter run` / `flutter logs`) and a daily-rotated file under
/// `<documents>/logs/qcopy-client-YYYY-MM-DD.log` once [initFileLogging] has
/// run — a crash of the resident desktop app must still leave its log behind.
///
/// The file sink is opt-in: tests and any process that never calls
/// [initFileLogging] only write to the console. Logging failures are always
/// swallowed — a broken logger must never take down the feature it observes.
library;

import 'dart:async' show unawaited;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'error_reporting.dart' show captureReportingError;

Directory? _logDir;

/// Resolves and creates the log directory; returns the active log FILE path,
/// or null when the file sink could not start (console logging keeps working
/// either way).
Future<String?> initFileLogging({Directory? dir}) async {
  try {
    final base = dir ?? await getApplicationDocumentsDirectory();
    final logs = Directory(
      '${base.path}${Platform.pathSeparator}logs',
    );
    await logs.create(recursive: true);
    _logDir = logs;
    return currentLogFile;
  } catch (e) {
    _logDir = null; // a failed init must leave the sink off, not stale
    debugPrint('[qcopy][logging] file sink disabled: $e');
    return null;
  }
}

/// Path of the active log file, or null when the file sink is off.
String? get currentLogFile {
  final logs = _logDir;
  if (logs == null) return null;
  return '${logs.path}${Platform.pathSeparator}qcopy-client-${_dayStamp()}.log';
}

void _appendToFile(String line) {
  final path = currentLogFile;
  if (path == null) return;
  try {
    // Open/append/close per line: no handle to leak, nothing buffered, and the
    // day rollover is picked up automatically by re-deriving the path.
    final stamp = _timeStamp();
    File(path).writeAsStringSync('[$stamp] $line\n',
        mode: FileMode.append, flush: true);
  } catch (_) {
    // Never let a logging failure break the observed flow.
  }
}

String _dayStamp() {
  final now = DateTime.now();
  return '${now.year.toString().padLeft(4, '0')}-'
      '${now.month.toString().padLeft(2, '0')}-'
      '${now.day.toString().padLeft(2, '0')}';
}

String _timeStamp() {
  final now = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(now.hour)}:${two(now.minute)}:${two(now.second)}'
      '.${now.millisecond.toString().padLeft(3, '0')}';
}

/// Logs a pipeline error with a stable `[qcopy]` prefix (console + file).
void logPipelineError(String site, Object error, [StackTrace? stack]) {
  final line = '[qcopy][$site] ${error.runtimeType}: $error';
  debugPrint(line);
  _appendToFile(line);
  if (stack != null) {
    debugPrintStack(stackTrace: stack, maxFrames: 12);
    _appendToFile('stack:\n$stack');
  }
  unawaited(captureReportingError(error, stack));
}

/// Logs a pipeline progress step (info level) with the same `[qcopy]` prefix.
void logPipeline(String site, String message) {
  final line = '[qcopy][$site] $message';
  debugPrint(line);
  _appendToFile(line);
}
