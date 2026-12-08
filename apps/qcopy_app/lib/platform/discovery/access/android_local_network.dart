/// Android local-network entitlement over the [MainActivity] method channel.
///
/// Local network protection is keyed to the **device**, not the app's target
/// SDK: whether `ACCESS_LOCAL_NETWORK` gates LAN sockets is decided by what
/// the running OS enforces. The old targetSdk-keyed rule (granted below
/// target 37) was falsified in the field on 2026-12-06 — a MIUI aurora /
/// Android 17 (SDK 37) device blocked every LAN socket of a targetSdk-35
/// build, leaving the session spinning on connect timeouts. So this arm
/// trusts the Kotlin answer's actual grant state whenever the reporting
/// device enforces (SDK 36+), and stays granted below it, where the OS does
/// not enforce and a prompt would be pure noise.
///
/// A missing channel (unit tests, a build without the Kotlin handler) is
/// reported as granted: discovery must not be blocked by the absence of a gate
/// the platform would not enforce anyway.
library;

import 'package:flutter/services.dart';
import 'package:qcopy_app/core/di/debug_log.dart';

import '../local_network_access.dart';

class AndroidLocalNetworkAccess implements LocalNetworkAccess {
  static const MethodChannel _channel =
      MethodChannel('dev.qcopy.qcopy_app/local_network');
  static const String _tag = 'mdns.access';

  /// First device SDK where the OS enforces local-network protection
  /// (Android 16). Field-observed active on Android 17 / MIUI.
  static const int enforcedFromDeviceSdk = 36;

  const AndroidLocalNetworkAccess();

  @override
  String get id => 'android';

  @override
  Future<LanAccess> status() async {
    final status = await _status();
    if (status == null) return LanAccess.granted;
    if (!_enforced(status)) return LanAccess.granted;
    if (status['granted'] == true) return LanAccess.granted;
    // NOT permanentlyDenied here: rationale=false is Android's INITIAL state
    // before any request happens (field-proven 2026-12-06 — a first-run
    // Android 17 device reported rationale=false, and mapping that to
    // "won't ask again" skipped the dialog entirely and dead-ended pairing).
    // Only a rejected request may upgrade to permanentlyDenied (request()).
    return LanAccess.denied;
  }

  @override
  Future<LanAccess> request() async {
    final before = await status();
    if (before.isGranted) return before;

    logPipeline(_tag, 'requesting ACCESS_LOCAL_NETWORK');
    bool? granted;
    try {
      granted = await _channel.invokeMethod<bool>('request');
    } on PlatformException catch (e) {
      logPipeline(_tag, 'request errored: ${e.code} ${e.message}');
    }
    if (granted == true) return LanAccess.granted;
    final after = await _status();
    if (after == null) return LanAccess.denied;
    if (!_enforced(after)) return LanAccess.granted;
    if (after['granted'] == true) return LanAccess.granted;
    return _rationale(after) ? LanAccess.denied : LanAccess.permanentlyDenied;
  }

  static bool _enforced(Map<Object?, Object?> status) {
    // Missing deviceSdk (older native side): cannot know — fail open.
    final deviceSdk = (status['deviceSdk'] as num?)?.toInt() ?? 0;
    return deviceSdk >= enforcedFromDeviceSdk;
  }

  static bool _rationale(Map<Object?, Object?> status) =>
      status['rationale'] == true;

  Future<Map<Object?, Object?>?> _status() async {
    try {
      return await _channel.invokeMapMethod<Object?, Object?>('getStatus');
    } on PlatformException catch (e) {
      logPipeline(_tag, 'getStatus errored: ${e.code} ${e.message}');
      return null;
    } catch (e) {
      logPipeline(_tag, 'getStatus unavailable: $e');
      return null;
    }
  }
}
