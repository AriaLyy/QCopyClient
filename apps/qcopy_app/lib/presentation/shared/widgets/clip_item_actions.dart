/// Shared clip context-menu action model (P0-6 / AC17).
///
/// The action SET is extracted verbatim from the assistant page's
/// `showModalBottomSheet` (2026-10 snapshot): the branches below map 1:1 to
/// its `if` arms, so the desktop context menu, the tablet bottom sheet and
/// the legacy sheet all offer exactly the same actions:
///
///   * file   = 打开 / 隔空分享 / 下载 / 置顶·取消置顶 / 删除
///   * image  = 隔空分享 / 置顶·取消置顶 / 删除 (no 打开 — the tap route is
///     the fullscreen viewer)
///   * text   = 置顶·取消置顶 / 复制到剪贴板 / 删除
///
/// On hosts with an image clipboard arm (desktop, 2026-12-29 issue #202),
/// `imageActions` extends the picture-bearing sets:
///
///   * image           += 保存图片 / 复制图片 (after 隔空分享)
///   * image-shaped file += 复制图片 only (下载 already saves the file)
///
/// 隔空分享 appears only when the host offers a system share surface
/// (`nearbyShareProvider != null` — the desktop arms resolve null).
library;

import 'package:qcopy_sync/qcopy_sync.dart';

/// One entry of the shared clip context menu.
enum ClipItemAction {
  /// 打开 — system handler on the local copy (file clips only).
  open,

  /// 隔空分享 — the OS share sheet (when the host offers one).
  shareNearby,

  /// 下载 — stream to the local cache, then offer the save dialog.
  download,

  /// 保存图片 — image clips' save-as (their counterpart of 下载).
  saveImage,

  /// 复制图片 — put the picture on the system clipboard (image clipboard
  /// arm required).
  copyImage,

  /// 置顶 / 取消置顶 — one toggling entry.
  togglePin,

  /// 复制到剪贴板 — text clips only (the clipboard is text-only, A-ARCH-4).
  copyText,

  /// 删除.
  delete,
}

/// The action sequence for [type], in the legacy sheet's display order.
///
/// [pinned] does not change the sequence (the single toggle entry flips its
/// label); it is part of the signature so callers cannot forget which item
/// the menu is for. [imageActions] is the host's image-clipboard capability
/// AND the item being picture-bearing, already folded by the caller (the
/// shared menu computes `isDesktopHost && isImageShapedClip(item)`).
List<ClipItemAction> clipItemActionsFor(
  ClipItemType type, {
  required bool canShareNearby,
  required bool pinned,
  bool imageActions = false,
}) {
  final isFile =
      type == ClipItemType.fileSmall || type == ClipItemType.fileLarge;
  final isImage = type == ClipItemType.image;
  return [
    if (isFile) ClipItemAction.open,
    if (type != ClipItemType.text && canShareNearby)
      ClipItemAction.shareNearby,
    if (isFile) ClipItemAction.download,
    // 保存图片 only on pure image clips — a file clip's 下载 already
    // offers the save dialog, a second save entry would be noise.
    if (isImage && imageActions) ClipItemAction.saveImage,
    if (imageActions && (isImage || isFile)) ClipItemAction.copyImage,
    ClipItemAction.togglePin,
    if (type == ClipItemType.text) ClipItemAction.copyText,
    ClipItemAction.delete,
  ];
}

/// Callback bundle a page injects into the shared menu — every entry receives
/// the [RecentItem] the menu was opened for.
class ClipItemActionHandlers {
  /// Constructs the handler bundle.
  const ClipItemActionHandlers({
    required this.onOpen,
    required this.onShareNearby,
    required this.onDownload,
    required this.onTogglePin,
    required this.onCopyText,
    required this.onDelete,
    required this.onSaveImage,
    required this.onCopyImage,
  });

  /// 打开 (file clips).
  final Future<void> Function(RecentItem item) onOpen;

  /// 隔空分享.
  final Future<void> Function(RecentItem item) onShareNearby;

  /// 下载 → save-as flow.
  final Future<void> Function(RecentItem item) onDownload;

  /// 保存图片 (image clips).
  final Future<void> Function(RecentItem item) onSaveImage;

  /// 复制图片 — the image clipboard write (desktop hosts).
  final Future<void> Function(RecentItem item) onCopyImage;

  /// 置顶 / 取消置顶.
  final Future<void> Function(RecentItem item) onTogglePin;

  /// 复制到剪贴板 (text).
  final Future<void> Function(RecentItem item) onCopyText;

  /// 删除.
  final Future<void> Function(RecentItem item) onDelete;
}
