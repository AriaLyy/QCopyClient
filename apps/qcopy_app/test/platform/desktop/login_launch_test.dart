// 登录项静默启动 (2026-12 用户报告「开机启动时弹出窗口，只要静默启动到托盘」)。
//
// 开机自启项以前只登记可执行文件路径，进程分不清「用户手动打开」与
// 「登录项拉起」。这些测试钉住三件事：开关按整参数精确识别（不是子串）、
// 写进 Run 键的启动命令、以及「静默到用户第一次召唤为止」的会话状态。
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/desktop/login_launch.dart';

void main() {
  group('kAutostartLaunchSwitch', () {
    test('is the literal both runners key off', () {
      // windows/runner/flutter_window.cpp and macos/Runner/AppDelegate.swift
      // compare against this exact string — a silent drift here would leave
      // every login launch showing its window again.
      expect(kAutostartLaunchSwitch, '--autostart');
    });
  });

  group('launchedAtLogin', () {
    test('true when the process was started with the login switch', () {
      expect(launchedAtLogin(const ['--autostart']), isTrue);
    });

    test('false for a manual launch (no arguments)', () {
      expect(launchedAtLogin(const <String>[]), isFalse);
    });

    test('false for unrelated arguments', () {
      expect(launchedAtLogin(const ['--trace-startup']), isFalse);
    });

    test('matches the whole argument — a longer switch or a path that merely '
        'contains the text does not count', () {
      expect(launchedAtLogin(const ['--autostart-later']), isFalse);
      expect(launchedAtLogin(const [r'C:\--autostart\qcopy.exe']), isFalse);
    });

    test('the switch counts wherever it sits in the argument list', () {
      expect(
        launchedAtLogin(const ['--trace-startup', '--autostart']),
        isTrue,
      );
    });
  });

  group('loginRunCommand', () {
    test('quotes the executable and appends the login switch', () {
      expect(
        loginRunCommand(r'C:\Apps\QCopy\qcopy.exe'),
        '"C:\\Apps\\QCopy\\qcopy.exe" --autostart',
      );
    });

    test('a path with spaces stays ONE argument', () {
      // An unquoted Run value with spaces in the exe path is split by
      // CommandLineToArgvW at the first space — Windows then tries to launch
      // `C:\Program`.
      expect(
        loginRunCommand(r'C:\Program Files\QCopy\qcopy.exe'),
        '"C:\\Program Files\\QCopy\\qcopy.exe" --autostart',
      );
    });
  });

  group('isLegacyEntryFor', () {
    const exe = r'C:\Apps\QCopy\qcopy.exe';

    test('accepts the bare path earlier builds wrote', () {
      expect(isLegacyEntryFor(exe, exe), isTrue);
    });

    test('ignores letter case (Windows paths are case-insensitive)', () {
      expect(isLegacyEntryFor(r'c:\apps\qcopy\QCOPY.exe', exe), isTrue);
    });

    test('accepts a quoted bare path', () {
      expect(isLegacyEntryFor('"$exe"', exe), isTrue);
    });

    test('rejects the current command (already carries the switch)', () {
      expect(isLegacyEntryFor(loginRunCommand(exe), exe), isFalse);
    });

    test('rejects ANOTHER executable', () {
      expect(
        isLegacyEntryFor(
          r'D:\dev\build\windows\x64\runner\Debug\qcopy_app.exe',
          exe,
        ),
        isFalse,
      );
    });

    test('rejects a path that merely starts with the executable path', () {
      expect(isLegacyEntryFor('$exe.old', exe), isFalse);
      expect(
        isLegacyEntryFor(r'C:\Apps\QCopy\qcopy.exe.bak\x.exe', exe),
        isFalse,
      );
    });
  });

  group('LoginLaunchSession', () {
    test('a manual launch is never silent', () {
      final session = LoginLaunchSession();

      expect(session.silent, isFalse);
    });

    test('a login launch is silent until the user summons a window', () {
      final session = LoginLaunchSession();
      session.beginSilentStart();
      expect(session.silent, isTrue);

      session.endSilentStart();

      expect(session.silent, isFalse);
    });

    test('ending a start that was never silent is a no-op', () {
      final session = LoginLaunchSession();

      session.endSilentStart();

      expect(session.silent, isFalse);
    });

    test('the app-wide session starts out not silent', () {
      // Nothing in this test file begins a silent start on the singleton;
      // a stale `true` here would swallow reveals across the whole suite.
      expect(loginLaunchSession.silent, isFalse);
    });
  });
}
