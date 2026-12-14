// T-5 gate tests: the four core pages ride the glass panel — their scaffolds
// no longer paint an opaque window surface (the panel + aurora behind them
// are the material now, B design). The files preview pane obeys the shell
// band gating wired in T-4 (UA-3).
//
// Widget tests run on the default ProviderContainer: the session-derived
// stream providers degrade to AsyncError by design (app.dart note). Pages
// that need extra seams are skipped here and covered by the T-8 sweep.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/features/assistant/assistant_page.dart';
import 'package:qcopy_app/features/files/file_list_page.dart';
import 'package:qcopy_app/features/files/file_view_options.dart';
import 'package:qcopy_app/features/queue/queue_page.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

Widget _host(Widget page) {
  return ProviderScope(
    child: MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: QCopyShellScope(
        mode: QCopyShellMode.desktop,
        child: page,
      ),
    ),
  );
}

Future<void> _pumpScaffold(WidgetTester tester, Widget page) async {
  await tester.pumpWidget(_host(page));
  // First frame: AsyncNotifier prefs build is in flight; give the page one
  // more frame to settle its scaffold.
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('core pages ride the glass panel (transparent scaffolds)', () {
    testWidgets('chat page paints no opaque window surface',
        (tester) async {
      await _pumpScaffold(tester, const AssistantPage());
      final scaffold = tester.widget<Scaffold>(
        find.byType(Scaffold, skipOffstage: false).first,
      );
      expect(scaffold.backgroundColor, Colors.transparent);
    });

    testWidgets('files page paints no opaque window surface',
        (tester) async {
      await _pumpScaffold(tester, const FileListPage());
      final scaffold = tester.widget<Scaffold>(
        find.byType(Scaffold, skipOffstage: false).first,
      );
      expect(scaffold.backgroundColor, Colors.transparent);
    });

    testWidgets('favorites page paints no opaque window surface',
        (tester) async {
      await _pumpScaffold(
        tester,
        const FileListPage(category: FileCategoryNav.favorite),
      );
      final scaffold = tester.widget<Scaffold>(
        find.byType(Scaffold, skipOffstage: false).first,
      );
      expect(scaffold.backgroundColor, Colors.transparent);
    });

    testWidgets('queue page paints no opaque window surface',
        (tester) async {
      await _pumpScaffold(tester, const QueuePage());
      final scaffold = tester.widget<Scaffold>(
        find.byType(Scaffold, skipOffstage: false).first,
      );
      expect(scaffold.backgroundColor, Colors.transparent);
    });
  });

  group('files preview pane band gating (wired)', () {
    test('gating helper matches UA-3', () {
      expect(filePreviewVisibleFor(QCopyShellMode.desktop), isTrue);
      expect(filePreviewVisibleFor(QCopyShellMode.narrowDock), isFalse);
    });
  });
}
