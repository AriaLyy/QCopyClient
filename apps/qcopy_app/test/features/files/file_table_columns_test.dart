// T04 · File-table column set (方案 B, 2026-11).
//
// 方案 B  reinstates the 类型 column the 2026-10 redesign had dropped: the
// table is 名称 / 类型 / 大小 / 时间 again, in that order, with the leading
// 22px type block carrying the same hue as the 类型 label. 来源 stays gone
// (the device lives in the detail pane).
//
// Which of the four RENDER is still width-driven ([fileTableColumnsFor]
// drops 类型 on a narrow pane) — this file pins the enum itself.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/features/files/widgets/file_table.dart';

void main() {
  group('FileTableColumn', () {
    test('the table renders 名称/类型/大小/时间, in that order', () {
      expect(
        FileTableColumn.values,
        [
          FileTableColumn.name,
          FileTableColumn.type,
          FileTableColumn.size,
          FileTableColumn.time,
        ],
      );
    });

    test('来源 stays deleted; the fixed columns keep their hard widths', () {
      expect(FileTableColumn.values.length, 4);
      // Guard by NAME, not by member reference: the deleted member must stay
      // deleted, and a resurrection would show up as an extra enum entry.
      final names = FileTableColumn.values.map((c) => c.name).toSet();
      expect(names, isNot(contains('source')));
      expect(names, {'name', 'type', 'size', 'time'});

      // 名称 flexes; the other three are hard right-aligned boxes.
      expect(fileTableColumnWidth(FileTableColumn.name), isNull);
      expect(fileTableColumnWidth(FileTableColumn.type), 72.0);
      expect(fileTableColumnWidth(FileTableColumn.size), 110.0);
      expect(fileTableColumnWidth(FileTableColumn.time), 110.0);
    });

    test('a narrow pane drops 类型 and keeps 名称/大小/时间', () {
      expect(
        fileTableColumnsFor(320),
        [
          FileTableColumn.name,
          FileTableColumn.size,
          FileTableColumn.time,
        ],
        reason: 'the name cell needs the room more than a redundant label',
      );
      expect(fileTableColumnsFor(520), FileTableColumn.values);
    });
  });
}
