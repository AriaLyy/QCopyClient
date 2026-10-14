// T-33 (US-T05 AC4 / AC-T31-3): contract tests for the 📎 file-picker adapter.
//
// The plugin itself is reached through the injectable [OpenFiles] seam, so
// these run on the host VM without a platform channel (LSP: the fake and the
// real plugin satisfy the same mapping contract).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/platform/shared/file_picker_impl.dart';

void main() {
  FilePickerImpl pickerReturning(List<FilePickerEntry>? entries) {
    return FilePickerImpl(openFiles: () async => entries);
  }

  group('FilePickerImpl.pickMultiple', () {
    test('a cancel (null result) is an empty selection, not an error',
        () async {
      expect(await pickerReturning(null).pickMultiple(), isEmpty);
    });

    test('maps every picked entry to a path/name/size triple', () async {
      final files = await pickerReturning(const [
        FilePickerEntry(
            name: 'report.pdf', path: '/sdcard/report.pdf', size: 2048),
        FilePickerEntry(
            name: 'clip.mp4', path: '/sdcard/clip.mp4', size: 900000),
      ]).pickMultiple();

      expect(files, hasLength(2));
      expect(files.first, isA<PickedFile>());
      expect(files[0].path, '/sdcard/report.pdf');
      expect(files[0].name, 'report.pdf');
      expect(files[0].size, 2048);
      expect(files[1].name, 'clip.mp4');
    });

    test('drops entries the platform surfaced without a readable path',
        () async {
      // content:// URIs on Android can arrive path-less; ClipSendService
      // streams from disk, so those entries must not reach the pipeline.
      final files = await pickerReturning(const [
        FilePickerEntry(name: 'ok.txt', path: '/cache/ok.txt', size: 12),
        FilePickerEntry(name: 'uri_only', size: 44),
        FilePickerEntry(name: 'empty_path', path: '', size: 7),
      ]).pickMultiple();

      expect(files, hasLength(1));
      expect(files.single.path, '/cache/ok.txt');
    });

    test('an empty pick list stays empty', () async {
      expect(await pickerReturning(const []).pickMultiple(), isEmpty);
    });
  });
}
