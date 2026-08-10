/// Platform-agnostic global-hotkey contract (Dependency Inversion).
///
/// qcopy_sync depends only on this abstraction, never on a host hotkey
/// framework. Each app injects a concrete implementation:
/// * macOS desktop — `MacosHotkey` (Carbon EventHotKey via `hotkey_manager`).
/// * Windows / mobile — future apps inject their own backends, reusing this
///   identical interface (Open/Closed: new platform = new implementation,
///   zero kernel change).
///
/// This file is pure Dart (zero host-framework dependency) so it can be shared
/// across every platform and unit-tested without Flutter. The trigger
/// callback is therefore a plain [HotkeyTriggerCallback] function type rather
/// than Flutter's `VoidCallback` (which lives in `dart:ui`).
library;

/// Callback invoked when a registered global hotkey is pressed anywhere on
/// the system (D-F02). Plain function type — kept framework-free so this
/// package stays pure Dart.
typedef HotkeyTriggerCallback = void Function();

/// Contract for platform-injected global hotkey registration.
///
/// Method-level responsibility split (ISP): registration and teardown are
/// independent operations so callers depend only on what they use.
///
/// Declared as a plain `abstract class` (not `abstract interface class`) so
/// that concrete platform implementations in the app package can `implement`
/// it across library boundaries.
abstract class HotkeyInterface {
  /// Registers the global hotkey identified by [accelerator] (e.g. `"cmd+k"`).
  ///
  /// [onTrigger] fires when the key combination is pressed anywhere on the
  /// system — even while another application is in the foreground — so the
  /// caller can summon an overlay (the ⌘K history popup, D-F02).
  ///
  /// Registering the same [accelerator] again replaces the previous callback.
  Future<void> register(String accelerator, HotkeyTriggerCallback onTrigger);

  /// Unregisters every previously registered global hotkey.
  Future<void> unregisterAll();
}
