// Regression (issue #202): the glass flyout's global anchor must be
// converted into the route overlay's LOCAL space before placement.
//
// The desktop glass shell nests the app navigator inside the sheet's
// content pane, so that overlay's origin sits at (rail width, title bar)
// in window coordinates. Before the fix a cursor position fed raw into the
// route's `Positioned` drifted every flyout right/down by exactly that
// offset — 右键菜单不贴光标. The same conversion serves anchorRect callers
// (filter dropdowns), which shared the drift.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_menu.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_surface.dart';

/// (rail width, title bar height) — where the shell's pane (and thus the
/// app's ONE navigator overlay) starts inside the desktop window.
const _paneOrigin = Offset(244, 40);

Future<void> _pumpPaneWithMenu(WidgetTester tester, Offset cursor) async {
  // The real desktop shell mounts the app's single (root) navigator inside
  // the sheet's content pane — reproduced here with MaterialApp.builder,
  // exactly the structure shell_scaffold builds. `showGeneralDialog` routes
  // to the root navigator by default, so the flyout lands in THIS overlay.
  await tester.pumpWidget(MaterialApp(
    builder: (context, child) => Stack(
      children: [
        Positioned(
          left: _paneOrigin.dx,
          top: _paneOrigin.dy,
          width: 600,
          height: 520,
          child: child!,
        ),
      ],
    ),
    home: Builder(
      builder: (paneContext) => Align(
        alignment: Alignment.topLeft,
        child: TextButton(
          onPressed: () {
            showGlassMenu<int>(
              context: paneContext,
              position: cursor,
              items: const [
                GlassMenuItem(value: 1, label: '打开'),
                GlassMenuItem(value: 2, label: '删除'),
              ],
            );
          },
          child: const SizedBox(width: 40, height: 24),
        ),
      ),
    ),
  ));

  await tester.tap(find.byType(TextButton));
  await tester.pump(); // route enters the tree mid-animation
  await tester.pump(const Duration(milliseconds: 250));
}

void main() {
  testWidgets('cursor menu lands exactly at the cursor (overlay-local)',
      (tester) async {
    final cursor = _paneOrigin + const Offset(80, 60); // global (324, 100)
    await _pumpPaneWithMenu(tester, cursor);

    // Neither coordinate is near an edge: no clamping applies, the flyout's
    // top-left must equal the cursor. Raw window coords fed into the
    // pane-offset overlay would land (568, 140) instead.
    expect(
      tester.getTopLeft(find.byType(GlassPopup)),
      Offset(_paneOrigin.dx + 80, _paneOrigin.dy + 60),
    );
  });

  testWidgets('edge placement clamps against the pane, not the window',
      (tester) async {
    // Near the pane's bottom edge: the estimated-height clamp must keep the
    // flyout inside the pane (its own viewport), which the old window-sized
    // viewport math could not see.
    final cursor = _paneOrigin + const Offset(80, 470);
    await _pumpPaneWithMenu(tester, cursor);

    final topLeft = tester.getTopLeft(find.byType(GlassPopup));
    expect(topLeft.dy, lessThan(cursor.dy),
        reason: 'flipped up away from the pane bottom edge');
    expect(topLeft.dy, greaterThanOrEqualTo(_paneOrigin.dy),
        reason: 'never pushed above the pane top');
    expect(
      topLeft.dx,
      greaterThanOrEqualTo(_paneOrigin.dx),
      reason: 'left edge stays inside the pane',
    );
  });
}
