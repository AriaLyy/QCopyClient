Future<NavigatorState> _pumpHome(WidgetTester tester) async {
  // 液态玻璃 B bands (2026-12): the rail-tab tests drive the EXPANDED glass
  // sidebar, so the window must sit in the wide band (≥900). The default
  // 800×600 test viewport landed in the old tablet band — since the B-final
  // redesign that band is the 64px icon dock (labels collapsed), which the
  // text-tap assertions below can't reach.
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_bootApp());
  await tester.pumpAndSettle();
  expect(find.byType(AssistantPage), findsOneWidget);
  return tester.state(find.byType(Navigator).first);
}
