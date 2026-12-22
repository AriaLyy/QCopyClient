Future<NavigatorState> _pumpHome(WidgetTester tester) async {
  await tester.pumpWidget(_bootApp());
  await tester.pumpAndSettle();
  expect(find.byType(AssistantPage), findsOneWidget);
  return tester.state(find.byType(Navigator).first);
}
