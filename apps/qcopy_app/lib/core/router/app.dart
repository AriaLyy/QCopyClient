/// Root widget for the QCopy mobile shell.
///
/// Wires the Clay Trust mobile themes ([QCopyTheme]), l10n delegates
/// ([AppLocalizations]) and the five-route table (UI design §2.1) into a
/// [MaterialApp]. The [StartupGate] below `home` branches the first launch
/// by pairing state (AC-T25-2).
///
/// T-34: the builder mounts the receive-pipeline UI surfaces above the
/// Navigator — the notification-tap deep-link ([NotificationTapRouter]) and
/// the foreground light toast ([BroadcastToastHost]) — and installs the
/// localized notification copy into [broadcastLabelsProvider]. The derived
/// stream providers degrade to AsyncError while the session-config seams
/// are still placeholders (pre-integration, same convention as T-28), so
/// the shell renders normally in tests and before full wiring.
///
/// AC-T25-3: theme tokens applied (no hardcoded HEX).
/// AC-T25-4: all user-visible strings sourced from ARB (no literals).
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/di/broadcast_providers.dart';
import 'package:qcopy_app/core/di/platform_providers.dart' show desktopDensityProvider;
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/assistant/assistant_page.dart';
import 'package:qcopy_app/features/pairing/manual/manual_pairing_page.dart';
import 'package:qcopy_app/features/pairing/pairing_page.dart';
import 'package:qcopy_app/core/router/window_shell.dart';
import 'package:qcopy_app/features/files/file_list_page.dart';
import 'package:qcopy_app/features/history/popup/history_popup_page.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_page.dart';
import 'package:qcopy_app/features/revoked/revoked_page.dart';
import 'package:qcopy_app/features/settings/settings_page.dart';
import 'package:qcopy_app/features/settings/settings_providers.dart'
    show settingsLocaleProvider, themeModeProvider;
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/router/startup_gate.dart';
import 'package:qcopy_app/presentation/shared/widgets/broadcast_toast.dart';
import 'package:qcopy_app/presentation/shared/widgets/notification_tap_router.dart';
import 'package:qcopy_app/services/mobile_broadcast_service.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

// User-selected theme mode + language override live in the settings module
// since T-36 (the settings page is their only writer — desktop §5.2
// pattern); the shell only watches them below.

/// The app's navigator key.
///
/// Surfaces above the Navigator (notification-tap router) drive navigation
/// through this key; tests inject their own.
final appNavigatorKey = GlobalKey<NavigatorState>();

/// The top-level MaterialApp for QCopy mobile.
class QCopyApp extends ConsumerWidget {
  /// Constructs the app. Typically wrapped in a [ProviderScope] by main().
  const QCopyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final desktop = ref.watch(desktopDensityProvider);
    return MaterialApp(
      navigatorKey: appNavigatorKey,
      onGenerateTitle: (context) => AppLocalizations.of(context)!.appTitle,
      theme: desktop ? QCopyTheme.desktopLightTheme : QCopyTheme.lightTheme,
      darkTheme: desktop ? QCopyTheme.desktopDarkTheme : QCopyTheme.darkTheme,
      themeMode: ref.watch(themeModeProvider),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: ref.watch(settingsLocaleProvider),
      routes: {
        Routes.assistant: (_) => const AssistantPage(),
        Routes.settings: (_) => const SettingsPage(),
        Routes.pairing: (_) => const PairingPage(),
        Routes.pairingManual: (_) => const ManualPairingPage(),
        Routes.revoked: (_) => const RevokedPage(),
        Routes.history: (_) => const HistoryPopupPage(),
        Routes.pairingGuide: (_) => const PairingGuidePage(),
        Routes.files: (_) => const FileListPage(),
      },
      home: const StartupGate(),
      builder: (context, child) {
        _scheduleNotificationLabelSync(context, ref);
        return WindowIntentShell(
          navigatorKey: appNavigatorKey,
          child: NotificationTapRouter(
            navigatorKey: appNavigatorKey,
            child: BroadcastToastHost(child: child ?? const SizedBox.shrink()),
          ),
        );
      },
    );
  }

  /// Installs the current locale's notification copy into the receive
  /// pipeline (the service is plain Dart with no BuildContext).
  ///
  /// Deferred to a post-frame callback: Riverpod forbids modifying a
  /// provider while the tree is building. Write-if-title-changed keeps the
  /// no-op cheap; the provider has no listeners, so it never rebuilds
  /// anything. [l10n] is captured before the callback — resolvers are
  /// plain objects and stay valid after unmount.
  void _scheduleNotificationLabelSync(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    if (ref.read(broadcastLabelsProvider).fileTitle ==
        l10n.notificationFileTitle) {
      return;
    }
    final labels = BroadcastNotificationLabels(
      fileTitle: l10n.notificationFileTitle,
      fileBody: (name, size, device) =>
          l10n.notificationFileBody(name, size, device),
      summaryTitle: (count) => l10n.notificationSummaryTitle(count),
      summaryBody: (names) =>
          l10n.notificationSummaryBody(names.take(3).join('、')),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(broadcastLabelsProvider.notifier).state = labels;
    });
  }
}
