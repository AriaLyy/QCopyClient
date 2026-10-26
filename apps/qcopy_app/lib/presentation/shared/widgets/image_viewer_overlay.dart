/// 全应用图片预览蒙层（需求 4 / F 预览②，2026-10）。
///
/// 为什么需要这一层：`QCopyDesktopShell` 包在 `MaterialApp.builder` 里，左
/// rail 与 Navigator 是**兄弟**——任何在 Navigator 里 push 的路由（包括
/// Dialog）都只能渲染在 Expanded 的内容区里，蒙层盖不住左 rail。需求 4 要
/// 的是「覆盖整个应用的半透明遮罩」，所以蒙层必须挂在 shell 自己的 Stack
/// 顶端，与 rail 同级。
///
/// 分工：
///   * `none` 档（手机 / 无 shell 的窄窗）→ 仍走 [showImageViewer] 的
///     Navigator 路由，移动端行为零变化（AC5）；
///   * rail 档（桌面 / 平板）→ [showAppImageViewer] 把请求写进
///     [imageViewerOverlayProvider]，由 [ImageViewerOverlayLayer] 渲染；
///     关闭时 completer 结算，调用方 `await` 的那一行照常返回（与路由版
///     语义一致）。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/presentation/shared/widgets/image_viewer.dart';

/// 一次存活的全应用预览请求。
class ImageViewerOverlayRequest {
  /// 构造请求。[initialIndex] 已在合法区间内。
  ImageViewerOverlayRequest({
    required this.entries,
    required this.loader,
    required this.onDownload,
    required this.initialIndex,
  });

  /// 画廊（顺序 = 宿主给的顺序）。
  final List<ImageViewerEntry> entries;

  /// 字节解析器。
  final ImageViewerBytesLoader loader;

  /// 补拉动作。
  final ImageViewerDownload onDownload;

  /// 起始页。
  final int initialIndex;

  final Completer<void> _closed = Completer<void>();

  /// 预览关闭时结算（调用方据此恢复 `await` 语义）。
  Future<void> get closed => _closed.future;

  /// 关闭预览（点蒙层 / ✕ / Esc）。
  void close() {
    if (!_closed.isCompleted) _closed.complete();
  }
}

/// 当前全应用预览请求；null = 未打开。
final imageViewerOverlayProvider =
    StateProvider<ImageViewerOverlayRequest?>((ref) => null);

/// 打开图片预览：rail 档走**全应用蒙层**，其余档走原来的路由（手机零回归）。
Future<void> showAppImageViewer(
  BuildContext context, {
  required List<ImageViewerEntry> entries,
  required ImageViewerBytesLoader loader,
  required ImageViewerDownload onDownload,
  int initialIndex = 0,
}) {
  if (entries.isEmpty) return Future<void>.value();
  final index = initialIndex.clamp(0, entries.length - 1);

  if (QCopyShellScope.modeOf(context) == QCopyShellMode.none) {
    return showImageViewer(
      context,
      entries: entries,
      loader: loader,
      onDownload: onDownload,
      initialIndex: index,
    );
  }

  final container = ProviderScope.containerOf(context, listen: false);
  final request = ImageViewerOverlayRequest(
    entries: entries,
    loader: loader,
    onDownload: onDownload,
    initialIndex: index,
  );
  container.read(imageViewerOverlayProvider.notifier).state = request;
  return request.closed.then((_) {
    if (identical(container.read(imageViewerOverlayProvider), request)) {
      container.read(imageViewerOverlayProvider.notifier).state = null;
    }
  });
}

/// shell Stack 的顶层：没有任何请求时是零尺寸占位（不挡点击、不参与布局）。
///
/// 自带一个 [Overlay]：本层挂在 `MaterialApp.builder` 里，Navigator 的
/// Overlay 是它的**兄弟**而不是祖先，预览器里的 Tooltip 会因此报
/// 「No Overlay widget found」。自建 Overlay 也顺便给了 tooltip 浮层落点。
class ImageViewerOverlayLayer extends ConsumerWidget {
  /// 构造蒙层宿主。
  const ImageViewerOverlayLayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final request = ref.watch(imageViewerOverlayProvider);
    if (request == null) return const SizedBox.shrink();
    return Positioned.fill(
      child: Overlay(
        key: ObjectKey(request),
        initialEntries: [
          OverlayEntry(
            builder: (_) => ImageViewerPage(
              key: ObjectKey(request),
              entries: request.entries,
              loader: request.loader,
              onDownload: request.onDownload,
              initialIndex: request.initialIndex,
              onClose: request.close,
            ),
          ),
        ],
      ),
    );
  }
}
