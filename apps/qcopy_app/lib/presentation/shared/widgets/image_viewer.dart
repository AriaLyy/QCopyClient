/// 全屏图片查看器（2026-10：点聊天/文件里的图片直接看，不再借道系统相册）。
///
/// PageView 左右滑动在本会话的图片间翻页，photo_view 双指缩放 / 拖动；
/// 缩放比大于 1 时横向拖动归图片（翻页停用），回到 1:1 恢复翻页。
/// 还没拉到字节的图片给占位图标 + 顶部文件名，chrome 的补拉按钮拉字节。
///
/// 桌面/平板增强（2026-10，UI 方案 E 需求 4/5）：
///   * 全应用蒙层——Scaffold 背景是一层随主题的深色半透明遮罩（需求 4：
///     `QCopyColors.scrimLight/Dark`），背后应用被压暗但透得出；图片居中，
///     letterbox 透出蒙层而非实心黑。轻点蒙层关闭（顶部 translucent 命中层：
///     点按归蒙层关闭，拖拽与捏合穿透给 PageView/PhotoView）；
///   * 翻页 chrome——左右 chevron 按钮（首张隐左、末张隐右）、←/→ 方向键
///     （预览路由存活期间监听）、底部计数 pill「N / M」、约 200ms 横向过渡。
///
/// 组件不认识 Riverpod：字节与下载都由宿主注入（[ImageViewerBytesLoader] /
/// [ImageViewerDownload]），聊天页/文件页传 `bubblePreviewProvider` 与下载服务。
///
/// 两个入口（需求 4 的「整个应用」要盖住左 rail，Navigator 路由做不到）：
///   * [showImageViewer] —— Navigator 路由。手机 / 无 shell 的窄窗走这里
///     （AC5 零回归），[ImageViewerPage.onClose] 留空、路由自己 pop；
///   * `showAppImageViewer`（`image_viewer_overlay.dart`）—— rail 档走全应用
///     蒙层，由 shell 的 Stack 顶层渲染，宿主注入 [ImageViewerPage.onClose]。
library;

import 'dart:ui';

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

/// How the gallery is presented (2026-10-25 revision).
enum ImageViewerLayout {
  /// The whole window: a translucent mask over the app, tap the mask to
  /// dismiss. Phone bands and the chat page's full-screen lightbox.
  fullscreen,

  /// A half-screen popup panel: an OPAQUE backdrop (the page's own scrim
  /// dims what is behind it), no tap-to-dismiss inside the panel — the scrim,
  /// the ✕ and Esc close it. This is the desktop/tablet file-page preview.
  pane,
}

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
    this.onClose,
    this.layout = ImageViewerLayout.fullscreen,
  }) : _initialIndex = initialIndex;

  /// The gallery, in chat order (oldest → newest).
  final List<ImageViewerEntry> entries;

  /// Byte resolver injected by the host surface.
  final ImageViewerBytesLoader loader;

  /// Content pull injected by the host surface.
  final ImageViewerDownload onDownload;

  /// How to dismiss the viewer. Null on the Navigator path (the route pops
  /// itself); the full-app overlay layer passes its own closer because there
  /// is no route to pop there (需求 4).
  final VoidCallback? onClose;

  /// Full-window mask ([ImageViewerLayout.fullscreen]) or half-screen popup
  /// panel ([ImageViewerLayout.pane]).
  final ImageViewerLayout layout;

  final int _initialIndex;

  @override
  State<ImageViewerPage> createState() => _ImageViewerPageState();
}

class _ImageViewerPageState extends State<ImageViewerPage> {
  late final PageController _controller =
      PageController(initialPage: widget._initialIndex);
  late int _index = widget._initialIndex;

  final FocusNode _focusNode = FocusNode(debugLabel: 'image_viewer');

  /// Per-page bytes, memoised so swiping back never re-flashes a load.
  final Map<int, Future<List<int>?>> _loads = <int, Future<List<int>?>>{};

  /// Whether the current page's bytes are local (drives the chrome 补拉 bar).
  bool _currentHasBytes = false;

  @override
  void initState() {
    super.initState();
    _load(_index);
    // 需求 4：全应用蒙层挂在 shell 的 Stack 上，没有路由替它接管焦点，
    // `autofocus` 在同一 FocusScope 里已有焦点时不生效——显式请求一次，
    // ←/→ 与 Esc 才会落在蒙层而不是宿主页面（文件页自己就 autofocus）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// 关闭预览：路由版 pop 自己，蒙层版交还宿主注入的 closer。
  void _close() {
    final onClose = widget.onClose;
    if (onClose != null) {
      onClose();
      return;
    }
    Navigator.of(context).pop();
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

  /// 需求 5: 上一张（首页不动——不循环）。
  void _pageBack() {
    if (_index <= 0) return;
    _animateTo(_index - 1);
  }

  /// 需求 5: 下一张（末页不动——不循环）。
  void _pageForward() {
    if (_index >= widget.entries.length - 1) return;
    _animateTo(_index + 1);
  }

  /// 约 200ms 横向过渡（需求 5）。
  void _animateTo(int index) {
    _controller.animateToPage(
      index,
      duration: const Duration(milliseconds: 200),
      curve: QCopyMotion.easeOut,
    );
  }

  /// 翻页按钮：44px 圆形、毛玻璃（ClipOval + BackdropFilter）。
  ///
  /// 底色是**深色**半透明（不是 F 预览②稿里的白色 14%）：实机反馈「左右两个
  /// 切换图片按钮不明显」——图片本身经常是浅色截图，白底白字压在浅图上几乎
  /// 消失。深色 wash + 白色描边 + 投影在深色图和浅色图上都站得住，和底部计数
  /// pill 用同一个 0.55 黑。
  Widget _frostedNavButton({
    required Key key,
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Container(
      width: 44,
      height: 44,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Color(0x59000000),
            blurRadius: 12,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: ClipOval(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.55),
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.30),
                width: 1,
              ),
            ),
            child: IconButton(
              key: key,
              tooltip: tooltip,
              color: Colors.white,
              iconSize: 22,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              icon: Icon(icon),
              onPressed: onPressed,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // 需求 4：覆盖整个应用的「半透明遮罩」（深色蒙层）。图片居中，背后应用被
    // 压暗但透得出——整屏纯黑会把背后应用完全挡死，那不是蒙层。路由本就
    // opaque:false，这里只给 Scaffold 一个随主题的深色半透明底即可透出下层。
    // 半屏弹窗档（2026-10-25 修订）反过来：面板自身是实心深色底，压暗交给面板
    // 外那层蒙层做，letterbox 不再透出表格。
    final isPane = widget.layout == ImageViewerLayout.pane;
    final scrim = isPane
        ? QCopyColors.imageBackdrop
        : Theme.of(context).brightness == Brightness.dark
            ? QCopyColors.scrimDark
            : QCopyColors.scrimLight;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          // 需求 5: 左右方向键翻页——绑定活在预览路由的 Focus 上，路由弹出
          // 后监听随之消失（不会漏给宿主页面）。
          const SingleActivator(LogicalKeyboardKey.arrowLeft): _pageBack,
          const SingleActivator(LogicalKeyboardKey.arrowRight): _pageForward,
          const SingleActivator(LogicalKeyboardKey.escape): _close,
        },
        child: Focus(
          focusNode: _focusNode,
          autofocus: true,
          child: Scaffold(
            backgroundColor: scrim,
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
                  // 需求 4: 全应用蒙层——轻点任意空白关闭。translucent 的
                  // hitTest 把自己放进命中路径却返回 false，Stack 继续命中
                  // 下方 PageView：点按归蒙层，拖拽 / 捏合照旧穿透给图片。
                  // （图片的 double-tap 会 hold 住竞技场 300ms，蒙层的 tap
                  // 随后才 fire——见测试。）
                  // 半屏弹窗档不做这件事：面板是弹窗主体，关闭归外层蒙层 /
                  // ✕ / Esc，误触图片四周深色留白不该关掉整个弹窗。
                  if (!isPane)
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: _close,
                      ),
                    ),
                  // 需求 5: 左右翻页按钮（首张隐左、末张隐右）。F 预览②：
                  // 44px 圆形、半透明白底 rgba(255,255,255,.14) + 毛玻璃
                  // backdrop-blur(4px)。Positioned + Center 仅占按钮自身一列，
                  // 蒙层在其外仍可轻点关闭。
                  if (_index > 0)
                    Positioned(
                      left: QCopySpacing.space4,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: _frostedNavButton(
                          key: const Key('image_viewer_prev'),
                          icon: Icons.chevron_left,
                          tooltip: l10n.imageViewerPrevious,
                          onPressed: _pageBack,
                        ),
                      ),
                    ),
                  if (_index < widget.entries.length - 1)
                    Positioned(
                      right: QCopySpacing.space4,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: _frostedNavButton(
                          key: const Key('image_viewer_next'),
                          icon: Icons.chevron_right,
                          tooltip: l10n.imageViewerNext,
                          onPressed: _pageForward,
                        ),
                      ),
                    ),
                  // 顶部 chrome：左文件名（当前页 caption）、右关闭；计数
                  // 移到底部中央的 pill。Positioned 只钉左右上三边；Expanded
                  // 是 tight fill——loose Flexible + Spacer 的组合会在 caption
                  // 短时把关闭按钮缩到屏幕中部（尾部 flex 槽位不回流）。
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    child: SafeArea(
                      child: Row(
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(
                                  left: QCopySpacing.space4),
                              child: Text(
                                widget.entries[_index].caption,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .labelLarge
                                    ?.copyWith(color: Colors.white),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: l10n.imageViewerClose,
                            color: Colors.white,
                            icon: const Icon(Icons.close),
                            onPressed: _close,
                          ),
                        ],
                      ),
                    ),
                  ),
                  // 需求 5: 计数 pill 置底中央。IgnorePointer 保证它永不
                  // 抢走蒙层的轻点；补拉条在场时让位到其上方。
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: _currentHasBytes
                        ? QCopySpacing.space8
                        : QCopySpacing.space8 + 56,
                    child: IgnorePointer(
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: QCopySpacing.space3,
                            vertical: QCopySpacing.space1,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.55),
                            borderRadius:
                                BorderRadius.circular(QCopyRadius.pill),
                          ),
                          child: Text(
                            '${_index + 1} / ${widget.entries.length}',
                            // F 预览②: the position indicator is set in the
                            // monospace family — the digits stay put while the
                            // count changes under paging.
                            style: Theme.of(context)
                                .textTheme
                                .labelLarge
                                ?.copyWith(
                                  color: Colors.white,
                                  fontFamily: QCopyTypography.monoFontFamily,
                                ),
                          ),
                        ),
                      ),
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
          // Still resolving (or the pull failed): 文件名在顶部 chrome，这里
          // 只留一个占位图标——补拉按钮在 chrome 底部。
          return const Center(
            child: Icon(Icons.image_outlined,
                size: 48, color: Colors.white38),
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
      // 透明 letterbox：图片 contained 后四周留出的边透出 Scaffold 的蒙层，
      // 而不是实心黑把背后应用挡掉——需求 4 的「半透明遮罩覆盖整个应用」。
      backgroundDecoration: const BoxDecoration(color: Colors.transparent),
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
