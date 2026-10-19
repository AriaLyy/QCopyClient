/// 全屏图片查看器（2026-10：点聊天里的图片直接看，不再借道系统相册）。
///
/// PageView 左右滑动在本会话的图片间翻页，photo_view 双指缩放 / 拖动；
/// 缩放比大于 1 时横向拖动归图片（翻页停用），回到 1:1 恢复翻页。
/// 还没拉到字节的图片显示文件名 + 下载，字节落地后原页就地成图。
///
/// 组件不认识 Riverpod：字节与下载都由宿主注入（[ImageViewerBytesLoader] /
/// [ImageViewerDownload]），聊天页传 `bubblePreviewProvider` 与下载服务。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_view/photo_view.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_sync/qcopy_sync.dart' hide ConnectionState;

/// One gallery page: the record plus the caption shown under the picture.
class ImageViewerEntry {
  /// Creates an entry.
  const ImageViewerEntry({required this.item, required this.caption});

  /// The record whose bytes this page shows (identity = dedupHash).
  final RecentItem item;

  /// Filename caption.
  final String caption;
}

/// Resolves the bytes of one entry (memory-backed after the first read).
typedef ImageViewerBytesLoader = Future<List<int>?> Function(RecentItem item);

/// Pulls the content of one entry (a not-yet-local image's 下载 action).
typedef ImageViewerDownload = Future<void> Function(RecentItem item);

/// Pushes the fullscreen viewer above everything (chromeless, fade in).
Future<void> showImageViewer(
  BuildContext context, {
  required List<ImageViewerEntry> entries,
  required ImageViewerBytesLoader loader,
  required ImageViewerDownload onDownload,
  int initialIndex = 0,
}) {
  assert(entries.isNotEmpty, 'the viewer opens on at least one picture');
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder(
      opaque: false,
      transitionDuration: const Duration(milliseconds: 150),
      reverseTransitionDuration: const Duration(milliseconds: 120),
      pageBuilder: (_, __, ___) => ImageViewerPage(
        entries: entries,
        loader: loader,
        onDownload: onDownload,
        initialIndex: initialIndex.clamp(0, entries.length - 1),
      ),
      transitionsBuilder: (_, animation, __, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}

/// The fullscreen viewer surface.
class ImageViewerPage extends StatefulWidget {
  /// Creates the viewer.
  const ImageViewerPage({
    super.key,
    required this.entries,
    required this.loader,
    required this.onDownload,
    int initialIndex = 0,
  }) : _initialIndex = initialIndex;

  /// The gallery, in chat order (oldest → newest).
  final List<ImageViewerEntry> entries;

  /// Byte resolver injected by the host surface.
  final ImageViewerBytesLoader loader;

  /// Content pull injected by the host surface.
  final ImageViewerDownload onDownload;

  final int _initialIndex;

  @override
  State<ImageViewerPage> createState() => _ImageViewerPageState();
}

class _ImageViewerPageState extends State<ImageViewerPage> {
  late final PageController _controller =
      PageController(initialPage: widget._initialIndex);
  late int _index = widget._initialIndex;

  /// Per-page bytes, memoised so swiping back never re-flashes a load.
  final Map<int, Future<List<int>?>> _loads = <int, Future<List<int>?>>{};

  /// Whether the current page's bytes are local (drives the chrome 补拉 bar).
  bool _currentHasBytes = false;

  @override
  void initState() {
    super.initState();
    _load(_index);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _load(int index) {
    _loads.putIfAbsent(index, () => widget.loader(widget.entries[index].item));
    _loads[index]!.then((bytes) {
      if (!mounted || _index != index) return;
      final has = bytes != null && bytes.isNotEmpty;
      if (_currentHasBytes == has) return;
      setState(() => _currentHasBytes = has);
    });
  }

  Future<void> _downloadCurrent() async {
    final index = _index;
    final entry = widget.entries[index];
    setState(() {
      _loads[index] =
          widget.onDownload(entry.item).then((_) => widget.loader(entry.item));
    });
    _load(index);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              Navigator.of(context).pop(),
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: Colors.black,
            // SizedBox.expand, not just Scaffold.body: a Stack with a small
            // non-positioned child (the 48px chrome row) would otherwise size
            // itself to THAT child under loose constraints — which shrank the
            // whole gallery viewport to the height of the top bar.
            body: SizedBox.expand(
              child: Stack(
                children: [
                  Positioned.fill(
                    // The scope tells each PhotoView which axis the host
                    // scrolls along, so photo_view hands a horizontal drag to
                    // the PageView only while the picture still fits (or has
                    // panned to its own edge) and keeps it for panning while
                    // enlarged — the handoff InteractiveViewer could not make.
                    child: PhotoViewGestureDetectorScope(
                      axis: Axis.horizontal,
                      child: PageView.builder(
                        controller: _controller,
                        itemCount: widget.entries.length,
                        physics: const PageScrollPhysics(),
                        onPageChanged: (index) {
                          setState(() => _index = index);
                          _load(index);
                        },
                        itemBuilder: (context, index) {
                          // Cache-extent neighbours are built before their page
                          // change fires — resolve their bytes here, not only on
                          // arrival.
                          _load(index);
                          return _GalleryPage(
                            key: ValueKey(widget.entries[index].item.dedupHash),
                            entry: widget.entries[index],
                            bytes: _loads[index]!,
                          );
                        },
                      ),
                    ),
                  ),
                  SafeArea(
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: l10n.imageViewerClose,
                          color: Colors.white,
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        const Spacer(),
                        Padding(
                          padding: const EdgeInsets.only(right: 16),
                          child: Text(
                            '${_index + 1} / ${widget.entries.length}',
                            style: Theme.of(context)
                                .textTheme
                                .labelLarge
                                ?.copyWith(color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // The 补拉 action lives in the chrome, not inside the paged
                  // surface: a same-position button no matter which page is
                  // showing, and no gesture arena against the PageView.
                  if (!_currentHasBytes)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: SafeArea(
                        child: Padding(
                          padding: const EdgeInsets.all(QCopySpacing.space4),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              TextButton.icon(
                                onPressed: _downloadCurrent,
                                icon: const Icon(Icons.download_outlined),
                                label: Text(l10n.itemFileDownload),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One gallery page: the zoomable picture, or the honest placeholder while
/// the bytes are not local yet (the 补拉 button lives in the chrome).
class _GalleryPage extends StatelessWidget {
  const _GalleryPage({
    super.key,
    required this.entry,
    required this.bytes,
  });

  final ImageViewerEntry entry;
  final Future<List<int>?> bytes;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<int>?>(
      future: bytes,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (snapshot.connectionState != ConnectionState.done ||
            data == null ||
            data.isEmpty) {
          // Still resolving (or the pull failed): the name stays visible and
          // the chrome's 下载 button does the pulling.
          return Center(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.image_outlined,
                      size: 48, color: Colors.white38),
                  const SizedBox(height: 12),
                  Text(
                    entry.caption,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: Colors.white70),
                  ),
                ],
              ),
            ),
          );
        }
        return _ZoomableImage(bytes: Uint8List.fromList(data));
      },
    );
  }
}

/// Pinch-zoom / pan surface. photo_view's recognizer is built to live inside a
/// scrolling parent: the framework [InteractiveViewer]'s scale recognizer loses
/// the gesture arena to the PageView's drag, which truncates — on a real
/// finger, kills — every pinch as soon as there is a neighbour to page to.
class _ZoomableImage extends StatelessWidget {
  const _ZoomableImage({required this.bytes});

  final Uint8List bytes;

  @override
  Widget build(BuildContext context) {
    return PhotoView(
      imageProvider: MemoryImage(bytes),
      backgroundDecoration: const BoxDecoration(color: Colors.black),
      // photo_view reads a bare number as an absolute scale (1.0 = natural
      // pixels), so the resting state anchors on "contained" — fitted into the
      // viewport — and the ceiling is 5x that, not 5x the picture's own size.
      initialScale: PhotoViewComputedScale.contained,
      minScale: PhotoViewComputedScale.contained,
      maxScale: PhotoViewComputedScale.contained * 5,
      gaplessPlayback: true,
    );
  }
}
