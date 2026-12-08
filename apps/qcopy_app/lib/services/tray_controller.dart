/// System-tray orchestrator (T-19 / D-F04 / US-T11).
///
/// Subscribes to a [ConnectionStatus] stream (the `connectionStatusStream`
/// provider) and translates each snapshot into [TrayInterface] calls: the
/// status dot (AC-T19-1), tooltip with reconnect progress (AC-T19-3), and the
/// right-click context menu (AC-T19-2). Handles the KICKED flow — brief red
/// dot + toast + navigate to pairing (AC-T19-4) — and the manual sync
/// pause/resume toggle.
///
/// This controller owns no platform code: it depends on the injected
/// [TrayInterface] (DIP) so it is fully unit-testable with a fake tray.
library;

import 'dart:async';

import 'package:qcopy_sync/qcopy_sync.dart';

import 'tray_l10n.dart';

/// Stable action identifiers for tray context-menu items.
class TrayMenuAction {
  const TrayMenuAction._();

  /// Open the history popup (⌘K equivalent).
  static const openPopup = 'open_popup';

  /// Open the file list window.
  static const openFiles = 'open_files';

  /// Open the file-assistant window (📎 send surface).
  static const openAssistant = 'open_assistant';

  /// Toggle clipboard sync pause/resume.
  static const togglePause = 'toggle_pause';

  /// Open the settings window.
  static const openSettings = 'open_settings';

  /// Re-enter the pairing flow.
  static const repairPairing = 'repair_pairing';

  /// Quit the application.
  static const quit = 'quit';
}

/// Coordinates the system tray with the connection status stream.
class TrayController {
  /// Creates a controller.
  TrayController({
    required this.tray,
    required this.statusStream,
    required this.l10n,
    required this.onOpenPopup,
    required this.onOpenFiles,
    required this.onOpenAssistant,
    required this.onOpenSettings,
    required this.onRepairPairing,
    required this.onQuit,
    required this.onShowToast,
    required this.onNavigateToPairing,
  });

  /// Platform tray adapter (NSStatusItem on macOS).
  final TrayInterface tray;

  /// Observable connection status snapshots.
  final Stream<ConnectionStatus> statusStream;

  /// Localized tray strings.
  final TrayL10n l10n;

  /// Invoked when the user selects "open history popup".
  final Future<void> Function() onOpenPopup;

  /// Invoked when the user selects "files".
  final Future<void> Function() onOpenFiles;

  /// Invoked when the user selects "assistant" (the 📎 send surface).
  final Future<void> Function() onOpenAssistant;

  /// Invoked when the user selects "settings".
  final Future<void> Function() onOpenSettings;

  /// Invoked when the user selects "repair pairing".
  final Future<void> Function() onRepairPairing;

  /// Invoked when the user selects "quit".
  final Future<void> Function() onQuit;

  /// Invoked to show a system toast (e.g. KICKED).
  final Future<void> Function(String message) onShowToast;

  /// Invoked to navigate to the pairing guide (KICKED).
  final Future<void> Function() onNavigateToPairing;

  StreamSubscription<ConnectionStatus>? _subscription;
  ConnectionStatus _lastStatus = const ConnectionStatus.offline();
  bool _isPaused = false;
  bool _isStarted = false;

  /// Whether sync is currently manually paused.
  bool get isPaused => _isPaused;

  /// Subscribes to the status stream and renders the initial offline state.
  Future<void> start() async {
    if (_isStarted) return;
    _isStarted = true;
    // Registers the TrayListener — without it the adapter never receives
    // tray mouse/menu events (double-click summon, right-click menu), so
    // the tray renders but every interaction is dead.
    await tray.init();
    tray.setMenuActionHandler(_handleMenuActionSync);
    // Initial render before the first status event arrives.
    await _render(const ConnectionStatus.offline());
    _subscription = statusStream.listen(_onStatus);
  }

  /// Cancels the subscription and clears the menu-action handler.
  Future<void> stop() async {
    await _subscription?.cancel();
    _subscription = null;
    _isStarted = false;
    tray.setMenuActionHandler(null);
  }

  /// Toggles manual sync pause/resume and re-renders.
  Future<void> togglePause() async {
    _isPaused = !_isPaused;
    await _render(_lastStatus);
  }

  /// Routes a context-menu [action] to the corresponding callback.
  Future<void> handleMenuAction(String action) async {
    switch (action) {
      case TrayMenuAction.openPopup:
        await onOpenPopup();
      case TrayMenuAction.openFiles:
        await onOpenFiles();
      case TrayMenuAction.openAssistant:
        await onOpenAssistant();
      case TrayMenuAction.openSettings:
        await onOpenSettings();
      case TrayMenuAction.repairPairing:
        await onRepairPairing();
      case TrayMenuAction.quit:
        await onQuit();
      case TrayMenuAction.togglePause:
        await togglePause();
      default:
        // Unknown actions are ignored — the tray surface may add items later.
        break;
    }
  }

  // ── Internal ──────────────────────────────────────────────────────────

  void _onStatus(ConnectionStatus status) {
    _lastStatus = status;
    if (status.state == ConnectionState.needsPairing) {
      // KICKED / revoked — brief red dot + toast + navigate (AC-T19-4).
      // Fire-and-forget; ordering preserved by the await chain inside.
      _handleKicked();
      return;
    }
    _render(status);
  }

  void _handleMenuActionSync(String action) {
    // Bridge the sync tray callback to the async action router.
    handleMenuAction(action);
  }

  Future<void> _handleKicked() async {
    // Brief red/offline dot per UI §4.3 before the pairing window takes over.
    await tray.setState(TrayState.offline);
    await tray.setTooltip(l10n.tooltipOffline);
    await tray.setMenu(_menuFor(const ConnectionStatus.offline()));
    await onShowToast(l10n.kickedToast);
    await onNavigateToPairing();
  }

  Future<void> _render(ConnectionStatus status) async {
    final effective = _isPaused ? TrayState.paused : status.toTrayState();
    await tray.setState(effective);
    await tray.setTooltip(_isPaused ? l10n.tooltipPaused : _tooltipFor(status));
    await tray.setMenu(_menuFor(status));
  }

  String _tooltipFor(ConnectionStatus status) {
    switch (status.state) {
      case ConnectionState.online:
        return l10n.tooltipOnline;
      case ConnectionState.reconnecting:
        final seconds = status.secondsToNextRetry;
        if (seconds != null) {
          return l10n.tooltipReconnecting(status.reconnectAttempt, seconds);
        }
        return l10n.tooltipReconnectingNoCountdown(status.reconnectAttempt);
      case ConnectionState.offline:
        return l10n.tooltipOffline;
      case ConnectionState.needsPairing:
        // Shown only transiently; the kicked handler also uses the offline
        // tooltip. The pairing dot itself is driven by the pairing window.
        return l10n.tooltipOffline;
    }
  }

  List<TrayMenuItem> _menuFor(ConnectionStatus status) {
    final state = _isPaused ? TrayState.paused : status.toTrayState();
    return <TrayMenuItem>[
      TrayMenuItem(
        label: l10n.menuOpenPopup,
        action: TrayMenuAction.openPopup,
      ),
      const TrayMenuItem.separator(),
      TrayMenuItem(
        label: _statusLabel(state),
        action: '__status__',
        enabled: false,
        dotColor: _dotColorFor(state),
      ),
      TrayMenuItem(
        label: _isPaused ? l10n.menuResume : l10n.menuPause,
        action: TrayMenuAction.togglePause,
      ),
      const TrayMenuItem.separator(),
      TrayMenuItem(
        label: l10n.menuFiles,
        action: TrayMenuAction.openFiles,
      ),
      TrayMenuItem(
        label: l10n.menuAssistant,
        action: TrayMenuAction.openAssistant,
      ),
      TrayMenuItem(
        label: l10n.menuSettings,
        action: TrayMenuAction.openSettings,
      ),
      TrayMenuItem(
        label: l10n.menuRepairPairing,
        action: TrayMenuAction.repairPairing,
      ),
      const TrayMenuItem.separator(),
      TrayMenuItem(
        label: l10n.menuQuit,
        action: TrayMenuAction.quit,
      ),
    ];
  }

  String _statusLabel(TrayState state) {
    switch (state) {
      case TrayState.online:
        return l10n.menuStatusConnected;
      case TrayState.reconnecting:
        return l10n.menuStatusReconnecting;
      case TrayState.offline:
        return l10n.menuStatusDisconnected;
      case TrayState.pairing:
        return l10n.menuStatusPairing;
      case TrayState.paused:
        return l10n.menuStatusPaused;
    }
  }

  /// Semantic dot colour for the status row (the "●" glyph). Native menu
  /// adapters render it in state color; see tray_menu_bridge.dart for why
  /// pairing/paused reuse the red family (TrayState doc: hollow red dot).
  TrayDotColor _dotColorFor(TrayState state) {
    switch (state) {
      case TrayState.online:
        return TrayDotColor.online;
      case TrayState.reconnecting:
        return TrayDotColor.reconnecting;
      case TrayState.offline:
      case TrayState.pairing:
      case TrayState.paused:
        return TrayDotColor.offline;
    }
  }
}
