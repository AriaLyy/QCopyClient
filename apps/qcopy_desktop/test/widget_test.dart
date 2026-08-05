// T-16 widget test: app boots as MaterialApp with Clay Trust theme + l10n,
// and platform providers resolve to macOS implementations.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_desktop/l10n/generated/app_localizations.dart';
import 'package:qcopy_desktop/main.dart';
import 'package:qcopy_desktop/theme/qcopy_ui_tokens.dart';

void main() {
  group('QCopyDesktopApp boot (T-16)', () {
    testWidgets('renders MaterialApp with Clay Trust light theme',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const ProviderScope(child: QCopyDesktopApp()),
      );
      await tester.pumpAndSettle();

      final materialApp = tester.widget<MaterialApp>(
        find.byType(MaterialApp),
      );
      expect(materialApp, isNotNull);
      // Clay Trust light theme is the default.
      expect(materialApp.theme, QCopyTheme.lightTheme);
      expect(materialApp.theme!.useMaterial3, isTrue);
    });

    testWidgets('registers l10n delegates and supported locales',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const ProviderScope(child: QCopyDesktopApp()),
      );
      await tester.pumpAndSettle();

      final materialApp = tester.widget<MaterialApp>(
        find.byType(MaterialApp),
      );
      // AppLocalizations delegate must be wired.
      expect(
        materialApp.localizationsDelegates,
        contains(AppLocalizations.delegate),
      );
      expect(
        materialApp.localizationsDelegates,
        contains(GlobalMaterialLocalizations.delegate),
      );
      // Both zh and en supported.
      expect(
        materialApp.supportedLocales.map((l) => l.languageCode),
        containsAll(const ['zh', 'en']),
      );
    });

    testWidgets(
        'renders boot placeholder text from l10n (no hardcoded string)',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const ProviderScope(child: QCopyDesktopApp()),
      );
      await tester.pumpAndSettle();

      // Look up l10n from a context INSIDE the MaterialApp (the Scaffold
      // is a descendant where Localizations is resolved).
      final l10n = AppLocalizations.of(
        tester.element(find.byType(Scaffold)),
      );
      expect(l10n, isNotNull);
      // The placeholder text comes from ARB, not a literal in the widget.
      expect(find.text(l10n!.bootPlaceholder), findsOneWidget);
    });

    testWidgets('dark theme is provided as darkTheme', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(child: QCopyDesktopApp()),
      );
      await tester.pumpAndSettle();

      final materialApp = tester.widget<MaterialApp>(
        find.byType(MaterialApp),
      );
      expect(materialApp.darkTheme, QCopyTheme.darkTheme);
    });
  });
}
