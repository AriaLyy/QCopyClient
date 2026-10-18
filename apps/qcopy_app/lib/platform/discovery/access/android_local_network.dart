/// Android local-network entitlement over the [MainActivity] method channel.
///
/// Local network protection is keyed to the app's **target** SDK, not the
/// device's: below 37 the OS grants LAN access implicitly through `INTERNET`,
/// and `requestPermissions` for `ACCESS_LOCAL_NETWORK` comes back denied
/// without ever showing a dialog. So this arm reports granted while
/// `targetSdk < 37` and starts prompting the moment the target reaches 37 —
/// nothing else has to change then.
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

  /// First target SDK where `ACCESS_LOCAL_NETWORK` is a runtime permission.
  static const int enforcedFromTargetSdk = 37;

  const AndroidLocalNetworkAccess();

  @override
  String get id => 'android';

  @override
  Future<LanAccess> status() async {
    final status = await _status();
    if (status == null) return LanAccess.granted;
    if (!_enforced(status)) return LanAccess.granted;
    if (status['granted'] == true) return LanAccess.granted;
    return _rationale(status) ? LanAccess.denied : LanAccess.permanentlyDenied;
  }

  @override
  Future<LanAccess> request() async {
    final before = await status();
    if (before.isGranted) return before;
    if (before == LanAccess.permanentlyDenied) return before;

    logPipeline(_tag, 'requesting ACCESS_LOCAL_NETWORK');
    bool? granted;
    try {
      granted = await _channel.invokeMethod<bool>('request');
    } on PlatformException catch (e) {
      logPipeline(_tag, 'request errored: ${e.code} ${e.message}');
    }
    if (granted == true) return LanAccess.granted;
    return await status();
  }

  static bool _enforced(Map<Object?, Object?> status) {
    final targetSdk = (status['targetSdk'] as num?)?.toInt() ?? 0;
    return targetSdk >= enforcedFromTargetSdk;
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
