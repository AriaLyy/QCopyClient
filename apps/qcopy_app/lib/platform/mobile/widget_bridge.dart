/// The Dart↔native bridge for the home-screen widgets (widget iteration T-2).
///
/// The ONLY seam between the widget feature and the `home_widget` plugin:
/// [WidgetGateway] is what every other layer (writer, refresher, tests)
/// programs against, and [HomeWidgetGateway] is the thin adapter wrapping the
/// plugin's static API — it holds no logic, so the plugin surface it relies
/// on is pinned by `test/platform/mobile/widget_bridge_test.dart` (channel
/// `home_widget`, methods `saveWidgetData`/`updateWidget`, argument shapes —
/// verified against home_widget 0.10.0 sources).
///
/// Storage semantics (arch §3.2): the snapshot JSON string lives in Android
/// SharedPreferences under [kWidgetSnapshotKey]; the Kotlin side reads the
/// same prefs file via `HomeWidgetPlugin.getData(context)` (file name
/// "HomeWidgetPreferences", owned by the plugin — never re-derived here).
///
/// The provider qualified names below are the contract the Kotlin classes
/// (T-5/T-6) must register under — they live in the manifest receivers.
library;

import 'package:home_widget/home_widget.dart';

/// SharedPreferences key (both sides must use this literal).
const String kWidgetSnapshotKey = 'widget_snapshot';

/// Qualified names of the two AppWidgetProviders (package `dev.qcopy.qcopy_app`).
const String kListWidgetProviderName =
    'dev.qcopy.qcopy_app.widget.QCopyListWidgetProvider';
const String kHybridWidgetProviderName =
    'dev.qcopy.qcopy_app.widget.QCopyHybridWidgetProvider';

/// What the widget feature needs from the native side — nothing more
/// (arch ARCH-AS-10: one save + one poke, deliberately minimal so the plugin
/// surface stays small and pinnable).
abstract interface class WidgetGateway {
  /// Persists [snapshotJson] under [kWidgetSnapshotKey]. True when the
  /// platform reports the write as visible. May throw (network-less plugin
  /// errors surface as exceptions); a false/throw means the previous
  /// snapshot stays in place (PRD P1-3).
  Future<bool> save(String snapshotJson);

  /// Pokes both widget providers to re-render now. False when either
  /// provider could not be notified — harmless: the snapshot is already
  /// persisted and the system-driven onUpdate catches up later.
  Future<bool> refresh();
}

/// Production gateway backed by the home_widget plugin.
class HomeWidgetGateway implements WidgetGateway {
  const HomeWidgetGateway();

  @override
  Future<bool> save(String snapshotJson) async {
    return await HomeWidget.saveWidgetData(kWidgetSnapshotKey, snapshotJson) ??
        false;
  }

  @override
  Future<bool> refresh() async {
    var allNotified = true;
    for (final qualifiedName in [
      kListWidgetProviderName,
      kHybridWidgetProviderName,
    ]) {
      final notified =
          await HomeWidget.updateWidget(qualifiedAndroidName: qualifiedName) ??
          false;
      allNotified = allNotified && notified;
    }
    return allNotified;
  }
}
