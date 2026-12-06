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
import 'package:qcopy_app/platform/desktop/login_launch.dart'
    show kAutostartLaunchSwitch;
import 'package:qcopy_app/platform/desktop/macos_autostart.dart';

/// What builds ≤ 2026-11 wrote: the executable and nothing else — a login
/// launch was indistinguishable from a manual one.
const _legacyPlist = '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.qcopy.desktop</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/true</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <false/>
</dict>
</plist>''';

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

    // 登录项静默启动 (2026-12): launchd passes ProgramArguments to the
    // process verbatim, so this is what lets the app (and the runner) tell a
    // login launch from a manual one.
    test('ProgramArguments carries the login switch right after the executable',
        () {
      final plist = AutostartService.buildPlist(
        label: 'com.qcopy.desktop',
        executablePath: '/bin/true',
      );

      final exeAt = plist.indexOf('<string>/bin/true</string>');
      final switchAt =
          plist.indexOf('<string>$kAutostartLaunchSwitch</string>');
      expect(exeAt, greaterThanOrEqualTo(0));
      expect(switchAt, greaterThan(exeAt),
          reason: 'argv[0] is the executable; the switch must follow it');
    });
  });

  group('AutostartService.ensureCurrentCommand (silent login start, 2026-12)',
      () {
    late _InMemoryStore store;
    late AutostartService service;

    /// The call under test, against the current executable.
    late Future<bool> Function() ensure;

    setUp(() {
      store = _InMemoryStore();
      service = AutostartService(store: store);
      ensure = () => service.ensureCurrentCommand(executablePath: '/bin/true');
    });

    test('rewrites a legacy plist (executable only, no switch)', () async {
      store.written[await store.plistPath('com.qcopy.desktop')] = _legacyPlist;

      final updated = await ensure();

      expect(updated, isTrue);
      expect(
        store.written.values.single,
        AutostartService.buildPlist(
          label: 'com.qcopy.desktop',
          executablePath: '/bin/true',
        ),
      );
    });

    test('leaves a plist naming ANOTHER executable alone — a debug build '
        'must not hijack the login entry', () async {
      // `flutter run -d macos` runs build/macos/.../Debug/qcopy_app.app; the
      // plist belongs to the installed app and must stay its own.
      await service.enable(
          executablePath: '/Applications/QCopy.app/Contents/MacOS/qcopy');
      final installed = store.written.values.single;
      store.writeCount = 0;

      final updated = await ensure(); // current exe here is /bin/true

      expect(updated, isFalse);
      expect(store.written.values.single, installed,
          reason: 'rewriting it would make the next login start this '
              'build instead of the installed one');
      expect(store.writeCount, 0);
    });

    test('leaves an up-to-date plist untouched — no write at every boot',
        () async {
      await service.enable(executablePath: '/bin/true');
      store.writeCount = 0;

      final updated = await ensure();

      expect(updated, isFalse);
      expect(store.writeCount, 0);
    });

    test('does nothing while auto-start is off (must not switch it on)',
        () async {
      final updated = await ensure();

      expect(updated, isFalse);
      expect(await service.isEnabled(), isFalse);
      expect(store.written, isEmpty);
    });

    test('a read failure wraps into AutostartException', () async {
      final service = AutostartService(store: _ErrorStore());

      await expectLater(
        service.ensureCurrentCommand(executablePath: '/bin/true'),
        throwsA(isA<AutostartException>()),
      );
    });

    test('a refused rewrite wraps into AutostartException', () async {
      final service = AutostartService(
        store: _ErrorStore(readThrows: false),
      );

      await expectLater(
        service.ensureCurrentCommand(executablePath: '/bin/true'),
        throwsA(isA<AutostartException>()),
      );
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
  int writeCount = 0;

  @override
  Future<String> plistPath(String label) async =>
      '/Users/test/Library/LaunchAgents/$label.plist';

  @override
  Future<bool> exists(String path) async => written.containsKey(path);

  @override
  Future<String?> readString(String path) async => written[path];

  @override
  Future<void> writeString(String path, String content) async {
    writeCount++;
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
/// [readThrows] off makes reads answer the legacy plist, so a rewrite is
/// attempted and the write is what fails.
class _ErrorStore implements LaunchAgentStore {
  final bool deleteFails;
  final bool readThrows;
  _ErrorStore({this.deleteFails = false, this.readThrows = true});

  @override
  Future<String> plistPath(String label) async =>
      '/Users/test/Library/LaunchAgents/$label.plist';

  @override
  Future<bool> exists(String path) async => true;

  @override
  Future<String?> readString(String path) async {
    if (readThrows) throw FileSystemException('permission denied', path);
    return _legacyPlist;
  }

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
