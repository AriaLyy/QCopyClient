/// Windows registry auto-start adapter (T-44 / D-F05 Windows arm).
///
/// Mirrors [AutostartService]'s lifecycle (enable / disable / isEnabled)
/// against the per-user registry Run key
/// `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` — the Windows
/// counterpart of the macOS LaunchAgent plist (UI design §5.2). The service
/// implements [AutostartService]'s implicit interface so the settings layer
/// and `autostartProvider` need no type change.
///
/// The registry access is isolated behind the injectable [RegistryStore]
/// seam (mirroring [LaunchAgentStore]) so the lifecycle and error wrapping
/// are unit-testable without touching the real registry.
library;

import 'dart:ffi';
import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

import 'macos_autostart.dart' show AutostartException, AutostartService;
import 'login_launch.dart' show isLegacyEntryFor, loginRunCommand;

/// Abstract registry seam over one preselected key subtree.
abstract class RegistryStore {
  /// Reads a REG_SZ string value, or null when absent.
  String? readString(String valueName);

  /// Writes [value] as a REG_SZ string under [valueName].
  void writeString(String valueName, String value);

  /// Deletes [valueName]. Implementations must be idempotent (no-op when
  /// the value is absent).
  void delete(String valueName);
}

/// Production [RegistryStore] over advapi32 (Win32 FFI).
///
/// Scope is fixed at construction: the QCopy value lives under
/// [kRunKeySubPath] in HKEY_CURRENT_USER (per-user auto-start, no elevation).
class Win32RegistryStore implements RegistryStore {
  /// Creates the store over the per-user Run key.
  const Win32RegistryStore();

  @override
  String? readString(String valueName) {
    final key = _open(REG_SAM_FLAGS.KEY_QUERY_VALUE);
    if (key == 0) return null;
    final name = valueName.toNativeUtf16();
    try {
      final type = calloc<Uint32>();
      final size = calloc<Uint32>();
      final data = calloc<Uint8>(1024);
      size.value = 1024; // in/out: buffer capacity on entry
      try {
        final status = RegQueryValueEx(key, name, nullptr, type, data, size);
        if (status != ERROR_SUCCESS) return null;
        if (type.value != REG_SZ) return null;
        // REG_SZ payloads are NUL-terminated; toDartString() stops there.
        return data.cast<Utf16>().toDartString();
      } finally {
        calloc.free(type);
        calloc.free(size);
        calloc.free(data);
      }
    } finally {
      calloc.free(name);
      RegCloseKey(key);
    }
  }

  @override
  void writeString(String valueName, String value) {
    final key = _open(REG_SAM_FLAGS.KEY_SET_VALUE);
    if (key == 0) {
      throw AutostartException('Failed to open the Run registry key.');
    }
    final name = valueName.toNativeUtf16();
    final data = value.toNativeUtf16();
    try {
      final bytes = (value.length + 1) * 2; // UTF-16 + NUL terminator
      final status =
          RegSetValueEx(key, name, 0, REG_SZ, data.cast<Uint8>(), bytes);
      if (status != ERROR_SUCCESS) {
        throw AutostartException(
          'Failed to write the Run registry value (status $status).',
        );
      }
    } finally {
      calloc.free(name);
      calloc.free(data);
      RegCloseKey(key);
    }
  }

  @override
  void delete(String valueName) {
    final key = _open(REG_SAM_FLAGS.KEY_SET_VALUE);
    if (key == 0) return; // key absent ⇒ value absent ⇒ idempotent no-op
    final name = valueName.toNativeUtf16();
    try {
      RegDeleteValue(key, name); // ignore status: absence is success here
    } finally {
      calloc.free(name);
      RegCloseKey(key);
    }
  }

  static int _open(int access) {
    final phk = calloc<IntPtr>();
    final subKey = kRunKeySubPath.toNativeUtf16();
    try {
      final status = RegOpenKeyEx(
        HKEY_CURRENT_USER,
        subKey,
        0,
        access,
        phk,
      );
      return status == ERROR_SUCCESS ? phk.value : 0;
    } finally {
      calloc.free(subKey);
      calloc.free(phk);
    }
  }
}

/// Registry sub-path of the per-user login Run key.
const String kRunKeySubPath =
    r'Software\Microsoft\Windows\CurrentVersion\Run';

/// Value name QCopy registers in the Run key (echoes the LaunchAgent label).
const String kAutostartValueName = 'qcopy_desktop';

/// Manages QCopy login auto-start via the Windows registry Run key.
///
/// Satisfies [AutostartService]'s implicit interface, so settings-layer
/// consumers and [autostartProvider] stay type-identical across platforms.
class WindowsAutostartService implements AutostartService {
  /// Creates the service. [store] defaults to the real Win32 registry
  /// backend; tests inject an in-memory fake.
  WindowsAutostartService({
    RegistryStore? store,
    String valueName = kAutostartValueName,
  })  : _store = store ?? const Win32RegistryStore(),
        _valueName = valueName;

  final RegistryStore _store;
  final String _valueName;

  /// Whether the Run key currently carries the QCopy value.
  @override
  Future<bool> isEnabled() async {
    try {
      return _store.readString(_valueName) != null;
    } catch (e) {
      throw AutostartException('Failed to read auto-start state.', cause: e);
    }
  }

  /// Registers the Run value so QCopy launches at login — silently: the
  /// command carries the login switch (2026-12), which the runner keys off to
  /// skip the first-frame reveal and keep the app in the tray.
  @override
  Future<void> enable({required String executablePath}) async {
    try {
      _store.writeString(_valueName, loginRunCommand(executablePath));
    } on AutostartException {
      rethrow;
    } catch (e) {
      throw AutostartException(
        'Failed to enable auto-start (could not write the Run value).',
        cause: e,
      );
    }
  }

  /// 自启已开启时，把指向当前 exe 的旧条目补成「带登录开关」的命令。
  ///
  /// 登录静默启动靠的就是这个开关，而 2026-12 之前的版本只写了裸 exe
  /// 路径：不补的话，升级后的第一次开机照旧弹窗。只升级本来就是这个
  /// 可执行文件的条目（[isLegacyEntryFor]）—— 指向别的 exe 的一律不碰，
  /// 否则调试包一跑就会把登录项改写成它自己。只在内容不同的时候写；
  /// 自启关着、已是现状、或属于别的 exe 时都不动。返回是否改写。
  @override
  Future<bool> ensureCurrentCommand({required String executablePath}) async {
    try {
      final registered = _store.readString(_valueName);
      if (registered == null) return false;
      final command = loginRunCommand(executablePath);
      // Windows paths are case-insensitive: a letter-case difference is not
      // drift.
      if (registered.toLowerCase() == command.toLowerCase()) return false;
      if (!isLegacyEntryFor(registered, executablePath)) return false;
      _store.writeString(_valueName, command);
      return true;
    } on AutostartException {
      rethrow;
    } catch (e) {
      throw AutostartException(
        'Failed to update the auto-start command (Run value).',
        cause: e,
      );
    }
  }

  /// Removes the Run value. Idempotent: a no-op when auto-start is off.
  @override
  Future<void> disable() async {
    try {
      _store.delete(_valueName);
    } catch (e) {
      throw AutostartException(
        'Failed to disable auto-start (could not delete the Run value).',
        cause: e,
      );
    }
  }
}
