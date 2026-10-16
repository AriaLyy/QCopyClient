// SPAKE2 over FFI — the app's implementation of the kernel [Spake2Client]
// seam, backed by `native/qcopy_spake2`, which wraps the very same `spake2`
// crate the Rust hub uses. Re-implementing the group in Dart would have to
// reproduce its scalar hashing, point encoding and transcript byte-for-byte,
// where a mismatch shows up as an unexplainable PAIRING_SPAKE2_FAIL.
//
// Shim lookup, in order:
//   1. `--dart-define=QCOPY_SPAKE2_PATH=/abs/path` (what start.sh passes in dev)
//   2. the QCOPY_SPAKE2_PATH environment variable
//   3. inside the app bundle / next to the executable
//   4. the bare soname, resolved by the system loader (Android jniLibs)
library;

import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:ffi/ffi.dart' as pkgffi;
import 'package:qcopy_sync/qcopy_sync.dart';

/// Compile-time shim path (dev runs pass it through `--dart-define`).
const String _definedShimPath = String.fromEnvironment('QCOPY_SPAKE2_PATH');

/// Raised when the shim cannot be loaded, or refuses an exchange.
class Spake2ShimException implements Exception {
  /// Creates a failure carrying a human-readable [message].
  const Spake2ShimException(this.message);

  /// What went wrong — safe to surface in a pairing error banner.
  final String message;

  @override
  String toString() => 'Spake2ShimException: $message';
}

typedef _LenNative = ffi.Size Function();
typedef _LenDart = int Function();

typedef _StartNative = ffi.Int32 Function(
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
    ffi.Pointer<ffi.Pointer<ffi.Void>>);
typedef _StartDart = int Function(
    ffi.Pointer<ffi.Uint8>,
    int,
    ffi.Pointer<ffi.Uint8>,
    int,
    ffi.Pointer<ffi.Uint8>,
    int,
    ffi.Pointer<ffi.Uint8>,
    int,
    ffi.Pointer<ffi.Pointer<ffi.Void>>);

typedef _FinishNative = ffi.Int32 Function(ffi.Pointer<ffi.Void>,
    ffi.Pointer<ffi.Uint8>, ffi.Size, ffi.Pointer<ffi.Uint8>, ffi.Size);
typedef _FinishDart = int Function(ffi.Pointer<ffi.Void>,
    ffi.Pointer<ffi.Uint8>, int, ffi.Pointer<ffi.Uint8>, int);

/// Resolved C ABI of `native/qcopy_spake2`.
class _Shim {
  const _Shim({
    required this.start,
    required this.finish,
    required this.messageLength,
    required this.keyLength,
  });

  final _StartDart start;
  final _FinishDart finish;

  final int messageLength;
  final int keyLength;

  static _Shim resolve(ffi.DynamicLibrary library) {
    return _Shim(
      start: library.lookupFunction<_StartNative, _StartDart>(
        'qcopy_spake2_start',
      ),
      finish: library.lookupFunction<_FinishNative, _FinishDart>(
        'qcopy_spake2_finish',
      ),
      messageLength: library
          .lookupFunction<_LenNative, _LenDart>('qcopy_spake2_msg_len')(),
      keyLength: library
          .lookupFunction<_LenNative, _LenDart>('qcopy_spake2_key_len')(),
    );
  }
}

/// [Spake2Client] backed by the Rust shim.
class FfiSpake2Client implements Spake2Client {
  /// Binds to [library], or to the shim discovered on disk.
  FfiSpake2Client({ffi.DynamicLibrary? library})
      : _library = library ?? _openShim();

  final ffi.DynamicLibrary _library;
  _Shim? _resolved;

  _Shim get _shim => _resolved ??= _Shim.resolve(_library);

  @override
  Spake2Session start({
    required String password,
    required String pairingId,
  }) {
    // Same derivation as the kernel's DartSpake2Client: the TOTP string is
    // stretched into the SPAKE2 password scalar, idA is the pairing code and
    // idB is the pinned hub identity — the shim stays byte-compatible.
    final passwordBytes = deriveSpake2Password(password);
    final idA = utf8.encode(pairingId);
    final idB = utf8.encode(kSpake2IdB);

    final shim = _shim;
    final result = pkgffi.using((arena) {
      final pw = _copyIn(arena, passwordBytes);
      final ia = _copyIn(arena, idA);
      final ib = _copyIn(arena, idB);
      final outMsg = arena<ffi.Uint8>(shim.messageLength);
      final outSession = arena<ffi.Pointer<ffi.Void>>();

      final code = shim.start(
        pw.pointer,
        pw.length,
        ia.pointer,
        ia.length,
        ib.pointer,
        ib.length,
        outMsg,
        shim.messageLength,
        outSession,
      );
      return (
        code: code,
        handle: outSession.value,
        message: List<int>.generate(shim.messageLength, (i) => outMsg[i]),
      );
    });

    if (result.code != 0) {
      throw Spake2ShimException(
          'qcopy_spake2_start failed (code ${result.code})');
    }
    return _FfiSpake2Session(shim, result.handle, result.message);
  }
}

/// Ownership: the shim frees the session inside `qcopy_spake2_finish` on every
/// outcome, so [Spake2Session.finish] must always be reached — the pairing
/// service decodes the hub message before starting a session for that reason.
class _FfiSpake2Session implements Spake2Session {
  _FfiSpake2Session(this._shim, this._handle, this._message);

  final _Shim _shim;
  ffi.Pointer<ffi.Void> _handle;
  final List<int> _message;

  @override
  List<int> publicKey() => List<int>.unmodifiable(_message);

  @override
  List<int> finish(List<int> peerPublicKey) {
    final shim = _shim;
    final handle = _handle;
    _handle = ffi.nullptr;

    return pkgffi.using((arena) {
      final peer = _copyIn(arena, peerPublicKey);
      final outKey = arena<ffi.Uint8>(shim.keyLength);
      final code = shim.finish(
        handle,
        peer.pointer,
        peer.length,
        outKey,
        shim.keyLength,
      );
      if (code != 0) {
        throw Spake2ShimException(
            'qcopy_spake2_finish failed (code $code) — the hub message does '
            'not belong to this exchange');
      }
      return List<int>.generate(shim.keyLength, (i) => outKey[i]);
    });
  }
}

({ffi.Pointer<ffi.Uint8> pointer, int length}) _copyIn(
  pkgffi.Arena arena,
  List<int> bytes,
) {
  // One byte even when empty: the shim requires a non-null pointer.
  final pointer = arena<ffi.Uint8>(bytes.isEmpty ? 1 : bytes.length);
  for (var i = 0; i < bytes.length; i++) {
    pointer[i] = bytes[i];
  }
  return (pointer: pointer, length: bytes.length);
}

ffi.DynamicLibrary _openShim() {
  for (final candidate in _shimCandidates()) {
    try {
      return ffi.DynamicLibrary.open(candidate);
    } on Object {
      continue;
    }
  }
  throw const Spake2ShimException(
    'SPAKE2 shim not found — launch through ./start.sh (it builds and passes '
    'the path), or run tool/build_spake2.sh and set QCOPY_SPAKE2_PATH.',
  );
}

List<String> _shimCandidates() {
  final fileName = Platform.isWindows
      ? 'qcopy_spake2.dll'
      : Platform.isMacOS
          ? 'libqcopy_spake2.dylib'
          : 'libqcopy_spake2.so';
  final platformDir = Platform.isWindows
      ? 'windows'
      : Platform.isMacOS
          ? 'macos'
          : 'linux';
  final sep = Platform.pathSeparator;
  final exeDir = File(Platform.resolvedExecutable).parent;

  return <String>[
    if (_definedShimPath.isNotEmpty) _definedShimPath,
    if (Platform.environment['QCOPY_SPAKE2_PATH']?.isNotEmpty ?? false)
      Platform.environment['QCOPY_SPAKE2_PATH']!,
    '$exeDir$sep$fileName',
    if (Platform.isMacOS) ...[
      '${exeDir.parent.path}${sep}Frameworks$sep$fileName',
      '${exeDir.parent.path}${sep}Resources$sep$fileName',
    ],
    // Staged by tool/build_spake2.sh; resolves under `flutter test`, whose CWD
    // is the package root.
    'native$sep$platformDir$sep$fileName',
    fileName,
  ];
}
