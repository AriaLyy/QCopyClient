import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:qcopy_desktop/main.dart';

void main() {
  testWidgets('desktop skeleton boots and renders placeholder',
      (WidgetTester tester) async {
    await tester.pumpWidget(const QCopyDesktopApp());

    // The app boots as a MaterialApp.
    expect(find.byType(MaterialApp), findsOneWidget);
    // The skeleton placeholder renders.
    expect(find.textContaining('QCopy'), findsWidgets);
  });
}
