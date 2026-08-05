/// Root widget for the QCopy desktop shell.
///
/// Wires the Clay Trust theme ([QCopyTheme]) and l10n delegates
/// ([AppLocalizations]) into a [MaterialApp]. The initial home is a simple
/// boot placeholder driven entirely by l10n strings — real pages (history
/// popup, settings, pairing guide) land in subsequent tasks (T-20+).
///
/// AC-T16-2: theme tokens applied (no hardcoded HEX).
/// AC-T16-3: all user-visible strings sourced from ARB (no literals).
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:qcopy_desktop/l10n/generated/app_localizations.dart';
import 'package:qcopy_desktop/theme/qcopy_ui_tokens.dart';

/// The top-level MaterialApp for QCopy desktop.
class QCopyDesktopApp extends StatelessWidget {
  /// Constructs the app. Typically wrapped in a [ProviderScope] by main().
  const QCopyDesktopApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      onGenerateTitle: (context) {
        return AppLocalizations.of(context)!.appTitle;
      },
      theme: QCopyTheme.lightTheme,
      darkTheme: QCopyTheme.darkTheme,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: const _BootPlaceholder(),
    );
  }
}

/// Minimal boot placeholder shown while the desktop shell initializes.
///
/// Every visible string flows from [AppLocalizations] — no hardcoded literals
/// (AC-T16-3). This widget is replaced by the real landing page once the
/// tray / connection flow is wired (T-19+).
class _BootPlaceholder extends StatelessWidget {
  const _BootPlaceholder();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.appTitle,
              style: theme.textTheme.headlineSmall,
            ),
            SizedBox(height: QCopySpacing.space2),
            Text(
              l10n.bootPlaceholder,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.textTheme.bodySmall?.color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
