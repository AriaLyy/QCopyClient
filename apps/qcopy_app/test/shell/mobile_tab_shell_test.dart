// T-3 gate tests: the mobile bottom tab shell — four glass tabs in the PRD
// order (聊天/文件/已收藏/传输队列, AS-2), droplet selection, in-session
// state retention across tab switches, and the selected tab surviving a
// restart (fresh container over the same store, AC-T3-2).
//
// Pages are injected as marker widgets so the test never depends on the real
// feature pages; the shell must treat them as opaque children.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/shell/mobile_tab.dart';
import 'package:qcopy_app/core/shell/mobile_tab_shell.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_droplet.dart';
import 'package:qcopy_app/services/window_preferences.dart';

class _FakeTabStore implements MobileTabStore {
  _FakeTabStore([this._value = MobileTab.chat]);

  MobileTab _value;
  int writes = 0;

  @override
  Future<MobileTab> read() async => _value;

  @override
  Future<void> write(MobileTab tab) async {
    _value = tab;
    writes++;
  }
}

Future<ProviderContainer> _host(
  WidgetTester tester,
  _FakeTabStore store,
) async {
  final container = ProviderContainer(overrides: [
    mobileTabStoreProvider.overrideWithValue(store),
  ]);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: Scaffold(body: MobileTabShell(
          pages: const [_Marker('聊天'), _Marker('文件'), _Marker('收藏'), _Marker('队列')],
        )),
      ),
    ),
  );
  // The notifier build resolves in microtasks (no real IO with the fake);
  // pump fixed amounts — the bar has no repeating animation, but the droplet
  // uses implicit animations, so avoid pumpAndSettle anyway.
  await container.read(mobileTabProvider.future);
  await tester.pump(const Duration(milliseconds: 100));
  return container;
}

/// A stateful marker page: counts internal taps so the test can prove the
/// IndexedStack keeps page state alive across tab switches (AC-T3-2, the
/// in-session half).
class _Marker extends StatefulWidget {
  const _Marker(this.label);

  final String label;

  @override
  State<_Marker> createState() => _MarkerState();
}

class _MarkerState extends State<_Marker> {
  int _taps = 0;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(widget.label, key: Key('marker_${widget.label}')),
          TextButton(
            key: Key('bump_${widget.label}'),
            onPressed: () => setState(() => _taps++),
            child: Text('$_taps'),
          ),
        ],
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('renders the four tabs in PRD order, chat first (AS-2)',
      (tester) async {
    await _host(tester, _FakeTabStore());
    expect(find.text('聊天'), findsWidgets); // tab label (and marker)
    expect(find.text('文件'), findsWidgets);
    expect(find.text('已收藏'), findsOneWidget);
    expect(find.text('传输队列'), findsOneWidget);
    // The chat page (index 0) is the visible one.
    expect(find.byKey(const Key('marker_聊天')), findsOneWidget);
    expect(find.byKey(const Key('marker_文件')), findsNothing);
  });

  testWidgets('tapping a tab switches the visible page and moves the droplet',
      (tester) async {
    final store = _FakeTabStore();
    final container = await _host(tester, store);
    expect(container.read(mobileTabProvider).value, MobileTab.chat);

    await tester.tap(find.text('传输队列'));
    // No repeating animation in this host — settle the droplet glide fully.
    await tester.pump();
    await tester.pumpAndSettle();
    expect(container.read(mobileTabProvider).value, MobileTab.queue);
    expect(find.byKey(const Key('marker_队列')), findsOneWidget);
    expect(find.byKey(const Key('marker_聊天')), findsNothing);

    // Droplet landed in the 4th quarter of the bar.
    final bar = tester.getRect(find.byType(MobileTabBar));
    final droplet = tester.getRect(find.byType(GlassDroplet));
        // The bar rect includes its 12px side padding; the droplet lands in the
    // 4th slot of the INNER width.
    expect(
      droplet.left,
      greaterThan(bar.left + 12 + (bar.width - 24) * 3 / 4 - 2),
    );

    await tester.tap(find.text('已收藏'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(container.read(mobileTabProvider).value, MobileTab.favorites);
    expect(find.byKey(const Key('marker_收藏')), findsOneWidget);
  });

  testWidgets('page state survives tab switches (IndexedStack)',
      (tester) async {
    await _host(tester, _FakeTabStore());

    // Bump the chat page's internal counter.
    await tester.tap(find.byKey(const Key('bump_聊天')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('bump_聊天')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('2'), findsOneWidget);

    // Away and back: the counter must still read 2.
    await tester.tap(find.text('文件'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('聊天'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('selected tab survives a restart over the same store',
      (tester) async {
    final store = _FakeTabStore();
    final container = await _host(tester, store);
    await tester.tap(find.text('已收藏'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(container.read(mobileTabProvider).value, MobileTab.favorites);

    // "Reboot": fresh container/host seeded with the persisted pick.
    expect(store.writes, 1);
    expect(store._value, MobileTab.favorites);
    final container2 = await _host(tester, _FakeTabStore(MobileTab.favorites));
    expect(container2.read(mobileTabProvider).value, MobileTab.favorites);
    expect(find.byKey(const Key('marker_收藏')), findsOneWidget);
  });

  testWidgets('touch targets meet the 48px mobile floor', (tester) async {
    await _host(tester, _FakeTabStore());
    final bar = tester.getRect(find.byType(MobileTabBar));
    expect(bar.height, greaterThanOrEqualTo(48));
  });
}
