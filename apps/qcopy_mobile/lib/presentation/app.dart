/// Root widget for the QCopy mobile shell.
///
/// Wires the Clay Trust mobile themes ([QCopyTheme]), l10n delegates
/// ([AppLocalizations]) and the five-route table (UI design §2.1) into a
/// [MaterialApp]. The [StartupGate] below `home` branches the first launch
/// by pairing state (AC-T25-2).
///
/// AC-T25-3: theme tokens applied (no hardcoded HEX).
/// AC-T25-4: all user-visible strings sourced from ARB (no literals).
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/presentation/pages/assistant/assistant_page.dart';
import 'package:qcopy_mobile/presentation/pages/pairing/manual/manual_pairing_page.dart';
import 'package:qcopy_mobile/presentation/pages/pairing/pairing_page.dart';
import 'package:qcopy_mobile/presentation/pages/revoked/revoked_page.dart';
import 'package:qcopy_mobile/presentation/pages/settings/settings_page.dart';
import 'package:qcopy_mobile/presentation/routes.dart';
import 'package:qcopy_mobile/presentation/startup_gate.dart';
import 'package:qcopy_mobile/theme/qcopy_ui_tokens.dart';

/// User-selected theme mode (T-25 data model: ThemeMode 状态).
///
/// Defaults to following the system; the settings page (T-35) writes this
/// provider — the shell never needs to change (OCP).
final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.system);

/// The top-level MaterialApp for QCopy mobile.
class QCopyMobileApp extends ConsumerWidget {
  /// Constructs the app. Typically wrapped in a [ProviderScope] by main().
  const QCopyMobileApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      onGenerateTitle: (context) => AppLocalizations.of(context)!.appTitle,
      theme: QCopyTheme.lightTheme,
      darkTheme: QCopyTheme.darkTheme,
      themeMode: ref.watch(themeModeProvider),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      routes: {
        Routes.assistant: (_) => const AssistantPage(),
        Routes.settings: (_) => const SettingsPage(),
        Routes.pairing: (_) => const PairingPage(),
        Routes.pairingManual: (_) => const ManualPairingPage(),
        Routes.revoked: (_) => const RevokedPage(),
      },
      home: const StartupGate(),
    );
  }
}
