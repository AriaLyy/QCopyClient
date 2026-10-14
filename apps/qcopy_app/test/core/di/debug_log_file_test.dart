// The core-path logger must mirror to a file, not just the console: a resident
// desktop app that crashes leaves no console behind.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/debug_log.dart';

String _dayStamp() {
  final now = DateTime.now();
  return '${now.year.toString().padLeft(4, '0')}-'
      '${now.month.toString().padLeft(2, '0')}-'
      '${now.day.toString().padLeft(2, '0')}';
}

void main() {
  test('progress and error lines both land in the dated log file', () async {
    final base = Directory.systemTemp.createTempSync('qcopy_log_sink');
    addTearDown(() => base.deleteSync(recursive: true));

    final path = await initFileLogging(dir: base);
    expect(path, isNotNull);
    expect(
      path!.endsWith(
          '${Platform.pathSeparator}logs'
          '${Platform.pathSeparator}qcopy-client-${_dayStamp()}.log'),
      isTrue,
      reason: 'daily file under <documents>/logs, got $path',
    );
    expect(currentLogFile, path);

    logPipeline('test.site', 'hello from progress');
    logPipelineError('test.site', StateError('boom'));

    final text = File(path).readAsStringSync();
    expect(text, contains('[qcopy][test.site] hello from progress'));
    expect(text, contains('[qcopy][test.site] StateError: Bad state: boom'));
    // Guards the interpolation: a bare `$_timeStamp()` would print the
    // function's own description into every line.
    expect(text, isNot(contains('Function')));
    expect(
      RegExp(r'^\[\d{2}:\d{2}:\d{2}\.\d{3}\] ').hasMatch(text.split('\n').first),
      isTrue,
      reason: 'each line is timestamped, got: ${text.split('\n').first}',
    );
  });

  test('unwritable log dir degrades to console-only, never throws', () async {
    // A regular file where a directory would be needed: create() must fail.
    final blocker = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}qcopy_log_blocker.bin')
      ..createSync()
      ..writeAsStringSync('x');
    addTearDown(() => blocker.deleteSync());

    final path = await initFileLogging(dir: Directory(blocker.path));

    expect(path, isNull);
    // Logging still has to be callable after a failed init.
    logPipeline('test.site', 'still alive');
  });
}
