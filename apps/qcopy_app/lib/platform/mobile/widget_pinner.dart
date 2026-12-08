/// In-app "pin widget to home screen" (settings → 桌面小组件, widget
/// iteration round 12).
///
/// Android 8+ `AppWidgetManager.requestPinAppWidget` behind a method channel
/// (MainActivity `dev.qcopy.qcopy_app/widget_pinner`). The platform answers
/// `true` when the system confirmation dialog was raised; `false` covers
/// every other case — launcher without pin support, a refused request, or a
/// non-Android host (channel missing) — and the caller surfaces the
/// manual-add guidance. The method NEVER throws.
library;

import 'package:flutter/services.dart';
import 'package:qcopy_app/platform/mobile/widget_bridge.dart';

/// Which QCopy widget the user wants on the home screen.
enum WidgetPinTarget {
  /// W1 — the 4x2 recent-clips list.
  list,

  /// W2 — the 4x3 featured-plus-history widget.
  hybrid,
}

/// Pins one of the QCopy widgets onto the launcher via the system dialog.
class WidgetPinner {
  const WidgetPinner({MethodChannel? channel})
      : _channel = channel ??
            const MethodChannel('dev.qcopy.qcopy_app/widget_pinner');

  final MethodChannel _channel;

  /// Asks the system to pin the target widget. Returns `true` only when the
  /// platform raised the confirmation dialog; `false` means the caller
  /// should show the manual-add guidance. Collapse-everything semantics on
  /// purpose — the dialog outcome itself is not observable (some launchers,
  /// MIUI included, are known not to fire the success callback).
  Future<bool> pin(WidgetPinTarget target) async {
    final provider = switch (target) {
      WidgetPinTarget.list => kListWidgetProviderName,
      WidgetPinTarget.hybrid => kHybridWidgetProviderName,
    };
    try {
      return await _channel
              .invokeMethod<bool>('pin', {'provider': provider}) ??
          false;
    } on Object {
      // MissingPluginException (non-Android host), PlatformException,
      // anything else — the guidance path handles all of them the same way.
      return false;
    }
  }
}
