// T-21 (D-F05) — macOS LaunchAgent auto-start tests (AC-T21-2).
//
// Seams under test:
//   * [AutostartService.buildPlist] — pure plist XML generation
//     (unit-tested directly, no filesystem / path_provider).
//   * [AutostartService.enable] / [disable] / [isEnabled] — LaunchAgent
//     lifecycle. Driven through the injectable [LaunchAgentStore] seam so no
//     real filesystem access happens here.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/desktop/macos_autostart.dart';

void main() {
  group('AutostartService.buildPlist (pure XML, AC-T21-2)', () {
    test('embeds the label and executable path', () {
      final plist = AutostartService.buildPlist(
        label: 'com.qcopy.desktop',
        executablePath: '/Applications/QCopy.app/Contents/MacOS/qcopy_desktop',
      );
      expect(plist, contains('<string>com.qcopy.desktop</string>'));
      expect(
        plist,
        contains(
          '<string>/Applications/QCopy.app/Contents/MacOS/qcopy_desktop</string>',
        ),
      );
    });

    test('declares RunAtLoad true (launch at login, D-F05)', () {
      final plist = AutostartService.buildPlist(
        label: 'com.qcopy.desktop',
        executablePath: '/bin/true',
      );
      expect(plist, contains('<key>RunAtLoad</key>'));
      expect(plist, contains('<true/>'));
    });

    test('is well-formed plist XML (DOCTYPE + root)', () {
      final plist = AutostartService.buildPlist(
        label: 'com.qcopy.desktop',
        executablePath: '/bin/true',
      );
      expect(plist, startsWith('<?xml version="1.0" encoding="UTF-8"?>'));
      expect(plist, contains('<!DOCTYPE plist'));
      expect(plist, contains('<plist version="1.0">'));
      expect(plist, contains('</plist>'));
    });

    test('wraps the executable in a ProgramArguments array', () {
      final plist = AutostartService.buildPlist(
        label: 'com.qcopy.desktop',
        executablePath: '/bin/true',
      );
      expect(plist, contains('<key>ProgramArguments</key>'));
      expect(plist, contains('<array>'));
      expect(plist, contains('</array>'));
    });
  });

  group('AutostartService.enable / disable / isEnabled (AC-T21-2)', () {
    late _InMemoryStore store;
    late AutostartService service;

    setUp(() {
      store = _InMemoryStore();
      service = AutostartService(store: store);
    });

    test('enable writes a LaunchAgent plist for the label', () async {
      await service.enable(
        executablePath: '/Applications/QCopy.app/Contents/MacOS/qcopy_desktop',
      );

      final path = store.written.keys.single;
      expect(path, contains('LaunchAgents'));
      expect(path, endsWith('com.qcopy.desktop.plist'));
      final content = store.written.values.single;
      expect(content, contains('<string>com.qcopy.desktop</string>'));
    });

    test('isEnabled reports true after enable, false before', () async {
      expect(await service.isEnabled(), isFalse);

      await service.enable(executablePath: '/bin/true');

      expect(await service.isEnabled(), isTrue);
    });

    test('disable removes the plist file', () async {
      await service.enable(executablePath: '/bin/true');
      expect(await service.isEnabled(), isTrue);

      await service.disable();

      expect(await service.isEnabled(), isFalse);
      expect(store.deleted, hasLength(1));
    });

    test('disable is an idempotent no-op when not enabled (boundary)', () async {
      // No plist written yet; disabling must not throw.
      await service.disable();

      expect(await service.isEnabled(), isFalse);
      expect(store.deleted, isEmpty);
    });

    test('toggle on then off then on round-trips cleanly', () async {
      await service.enable(executablePath: '/bin/true');
      expect(await service.isEnabled(), isTrue);

      await service.disable();
      expect(await service.isEnabled(), isFalse);

      await service.enable(executablePath: '/bin/true');
      expect(await service.isEnabled(), isTrue);
      // Only one plist file lives on disk at a time (same path overwritten).
      expect(store.written.keys.toSet(), hasLength(1));
    });
  });

  group('store failures (filesystem exception handling)', () {
    test('propagates a write error from the store', () async {
      final service = AutostartService(store: _ErrorStore());
      await expectLater(
        service.enable(executablePath: '/bin/true'),
        throwsA(isA<AutostartException>()),
      );
    });

    test('propagates a delete error from the store', () async {
      final service =
          AutostartService(store: _ErrorStore(deleteFails: true));
      await expectLater(
        service.disable(),
        throwsA(isA<AutostartException>()),
      );
    });
  });
}

/// In-memory LaunchAgent store: tracks written files (path -> content) and
/// deletions, resolving every label to a deterministic LaunchAgents path.
class _InMemoryStore implements LaunchAgentStore {
  final Map<String, String> written = <String, String>{};
  final List<String> deleted = <String>[];

  @override
  Future<String> plistPath(String label) async =>
      '/Users/test/Library/LaunchAgents/$label.plist';

  @override
  Future<bool> exists(String path) async => written.containsKey(path);

  @override
  Future<void> writeString(String path, String content) async {
    written[path] = content;
  }

  @override
  Future<void> delete(String path) async {
    deleted.add(path);
    written.remove(path);
  }
}

/// A store that always fails I/O, to exercise filesystem-error handling.
///
/// Reports the file as present ([exists] == true) so the delete path is
/// actually reached (otherwise [AutostartService.disable] correctly
/// short-circuits as an idempotent no-op — verified by the boundary test).
class _ErrorStore implements LaunchAgentStore {
  final bool deleteFails;
  _ErrorStore({this.deleteFails = false});

  @override
  Future<String> plistPath(String label) async =>
      '/Users/test/Library/LaunchAgents/$label.plist';

  @override
  Future<bool> exists(String path) async => true;

  @override
  Future<void> writeString(String path, String content) async {
    throw FileSystemException('disk full', path);
  }

  @override
  Future<void> delete(String path) async {
    if (deleteFails) {
      throw FileSystemException('permission denied', path);
    }
  }
}
