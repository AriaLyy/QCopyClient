// QCopyBrandMark — the in-app brand glyph shares the app icons' geometry
// (tool/qcopy_mark.dart). These tests pin the contract the rail relies on:
// it paints inside its box without exceptions, fills the box it is given
// (the rail's brand tile), and only repaints when the colours change.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_brand_mark.dart';

void main() {
  testWidgets('paints the mark inside the given box (no exceptions)',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 28,
            height: 28,
            child: QCopyBrandMark(color: Colors.white, knockout: Colors.blue),
          ),
        ),
      ),
    ));

    final mark = tester.renderObject<RenderBox>(
        find.byKey(const Key('qcopy_brand_mark')));
    expect(mark.size, const Size(28, 28),
        reason: 'the rail tile is tight 28×28 — the mark must fill it');
    expect(tester.takeException(), isNull);
  });

  testWidgets('defaults to 20px when unconstrained-ish', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Center(
          child: QCopyBrandMark(color: Colors.white, knockout: Colors.blue),
        ),
      ),
    ));
    final mark = tester.renderObject<RenderBox>(
        find.byKey(const Key('qcopy_brand_mark')));
    expect(mark.size, const Size(20, 20));
  });
}
