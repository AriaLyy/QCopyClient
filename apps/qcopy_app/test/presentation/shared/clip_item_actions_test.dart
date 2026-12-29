// T03 · Shared clip context-menu action-set test (P0-6 / AC17).
//
// The action set must stay EXACTLY the legacy showModalBottomSheet set:
//   file  = 打开 / 隔空分享 / 下载 / 置顶 / 删除
//   image = 隔空分享 / 置顶 / 删除
//   text  = 置顶 / 复制到剪贴板 / 删除
// with 隔空分享 dropped when the host has no near-field share surface.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/presentation/shared/widgets/clip_item_actions.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  group('clipItemActionsFor', () {
    test('file clips offer 打开 / 隔空分享 / 下载 / 置顶 / 删除 in order',
        () {
      final actions = clipItemActionsFor(
        ClipItemType.fileLarge,
        canShareNearby: true,
        pinned: false,
      );
      expect(actions, [
        ClipItemAction.open,
        ClipItemAction.shareNearby,
        ClipItemAction.download,
        ClipItemAction.togglePin,
        ClipItemAction.delete,
      ]);
    });

    test('image clips match the file set minus 打开', () {
      final actions = clipItemActionsFor(
        ClipItemType.image,
        canShareNearby: true,
        pinned: false,
      );
      expect(actions, [
        ClipItemAction.shareNearby,
        ClipItemAction.togglePin,
        ClipItemAction.delete,
      ]);
    });

    test('text clips offer 置顶 / 复制到剪贴板 / 删除 (no 打开, no 下载)',
        () {
      final actions = clipItemActionsFor(
        ClipItemType.text,
        canShareNearby: true,
        pinned: false,
      );
      expect(actions, [
        ClipItemAction.togglePin,
        ClipItemAction.copyText,
        ClipItemAction.delete,
      ]);
    });

    test('hosts without a near-field share surface drop 隔空分享 only', () {
      expect(
        clipItemActionsFor(
          ClipItemType.fileSmall,
          canShareNearby: false,
          pinned: false,
        ),
        [
          ClipItemAction.open,
          ClipItemAction.download,
          ClipItemAction.togglePin,
          ClipItemAction.delete,
        ],
      );
      expect(
        clipItemActionsFor(
          ClipItemType.image,
          canShareNearby: false,
          pinned: false,
        ),
        [ClipItemAction.togglePin, ClipItemAction.delete],
      );
      // Text never had a share entry — unchanged.
      expect(
        clipItemActionsFor(
          ClipItemType.text,
          canShareNearby: false,
          pinned: false,
        ),
        [
          ClipItemAction.togglePin,
          ClipItemAction.copyText,
          ClipItemAction.delete,
        ],
      );
    });

    test('pinned flag keeps the single toggle entry (label flips in the UI)',
        () {
      final pinned = clipItemActionsFor(
        ClipItemType.fileLarge,
        canShareNearby: true,
        pinned: true,
      );
      expect(pinned, contains(ClipItemAction.togglePin));
      expect(
        pinned,
        clipItemActionsFor(
          ClipItemType.fileLarge,
          canShareNearby: true,
          pinned: false,
        ),
      );
    });

    test('file_small and file_large share one branch (no missing 打开)', () {
      for (final type in ClipItemType.values) {
        if (type == ClipItemType.fileSmall || type == ClipItemType.fileLarge) {
          expect(
            clipItemActionsFor(type, canShareNearby: false, pinned: false)
                .first,
            ClipItemAction.open,
          );
        }
      }
    });
  });

  group('image clipboard actions (desktop hosts, issue #202)', () {
    test('image clips gain 保存图片 / 复制图片 after the share slot', () {
      expect(
        clipItemActionsFor(
          ClipItemType.image,
          canShareNearby: true,
          pinned: false,
          imageActions: true,
        ),
        [
          ClipItemAction.shareNearby,
          ClipItemAction.saveImage,
          ClipItemAction.copyImage,
          ClipItemAction.togglePin,
          ClipItemAction.delete,
        ],
      );
    });

    test('no share surface → 保存图片 / 复制图片 lead the set', () {
      expect(
        clipItemActionsFor(
          ClipItemType.image,
          canShareNearby: false,
          pinned: false,
          imageActions: true,
        ),
        [
          ClipItemAction.saveImage,
          ClipItemAction.copyImage,
          ClipItemAction.togglePin,
          ClipItemAction.delete,
        ],
      );
    });

    test('image-shaped file cards gain 复制图片 only (下载 already saves)', () {
      expect(
        clipItemActionsFor(
          ClipItemType.fileSmall,
          canShareNearby: false,
          pinned: false,
          imageActions: true,
        ),
        [
          ClipItemAction.open,
          ClipItemAction.download,
          ClipItemAction.copyImage,
          ClipItemAction.togglePin,
          ClipItemAction.delete,
        ],
      );
    });

    test('text clips are untouched by imageActions', () {
      expect(
        clipItemActionsFor(
          ClipItemType.text,
          canShareNearby: false,
          pinned: false,
          imageActions: true,
        ),
        [
          ClipItemAction.togglePin,
          ClipItemAction.copyText,
          ClipItemAction.delete,
        ],
      );
    });
  });
}
