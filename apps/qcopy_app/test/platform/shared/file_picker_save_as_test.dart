/// Save-as copy verification (2026-10): the copy to the user-chosen location
/// must be byte-complete before the app may report success.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/shared/file_picker_impl.dart';

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('qcopy_save_as');
  });
  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  test('copyAndVerify lands the full byte count', () async {
    final src = File('${tmp.path}${Platform.pathSeparator}src.bin')
      ..writeAsBytesSync(List.generate(4096, (i) => i % 256));
    final dest =
        '${tmp.path}${Platform.pathSeparator}dest.bin';

    await copyAndVerify(src.path, dest);

    expect(File(dest).readAsBytesSync(), src.readAsBytesSync());
  });

  test('a truncated destination is reported and the stub is deleted',
      () async {
    final dest = File('${tmp.path}${Platform.pathSeparator}short.bin')
      ..writeAsBytesSync(List.filled(40, 7));

    await expectLater(
      verifyCopiedBytes(dest.path, 100),
      throwsA(isA<FileSystemException>()),
    );
    expect(dest.existsSync(), isFalse,
        reason: 'an incomplete save must not linger as if it were real');
  });

  test('an exact-length destination passes', () async {
    final dest = File('${tmp.path}${Platform.pathSeparator}exact.bin')
      ..writeAsBytesSync(List.filled(100, 7));

    await verifyCopiedBytes(dest.path, 100);
    expect(dest.existsSync(), isTrue);
  });
}
