import 'package:flutter/services.dart';
import 'package:qcopy_app/core/di/debug_log.dart';

/// WifiManager.MulticastLock bridge.
///
/// Android filters received multicast packets unless the app holds a multicast
/// lock; the kernel only accepts group memberships (IP_ADD_MEMBERSHIP) while it
/// is held. The raw-mDNS backend joins the group on its own socket, so it must
/// hold this lock across the browse window.
///
/// [acquire] reports whether the lock is actually held and logs why not. A
/// silent failure here is indistinguishable from "the hub is not answering" on
/// a real device, which is exactly the confusion this path used to live in.
abstract class MulticastLock {
  /// Returns true when the lock is held for this process.
  Future<bool> acquire();

  Future<void> release();
}

/// Platform-channel implementation, safe to construct on any host: without a
/// plugin host the call reports false.
class PlatformMulticastLock implements MulticastLock {
  static const MethodChannel _channel =
      MethodChannel('dev.qcopy.qcopy_app/multicast_lock');
  static const String _tag = 'mdns.lock';

  const PlatformMulticastLock();

  @override
  Future<bool> acquire() async {
    try {
      final held = await _channel.invokeMethod<bool>('acquire') ?? false;
      logPipeline(_tag, 'acquire held=$held');
      return held;
    } on PlatformException catch (e) {
      logPipeline(_tag, 'acquire failed: ${e.code} ${e.message}');
      return false;
    } catch (e) {
      // MissingPluginException on hosts without the Kotlin handler — a real
      // configuration bug, not a normal "desktop has no lock" case.
      logPipeline(_tag, 'acquire failed: $e');
      return false;
    }
  }

  @override
  Future<void> release() async {
    try {
      await _channel.invokeMethod<void>('release');
    } catch (e) {
      logPipeline(_tag, 'release failed: $e');
    }
  }
}

/// No-op lock for hosts (and tests) without Android multicast filtering.
class NoopMulticastLock implements MulticastLock {
  const NoopMulticastLock();

  @override
  Future<bool> acquire() async => true;

  @override
  Future<void> release() async {}
}
