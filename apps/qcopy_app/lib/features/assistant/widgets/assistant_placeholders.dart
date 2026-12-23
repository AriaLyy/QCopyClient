/// T-31 UE placeholders (UI design §3): loading skeleton, first-run empty,
/// no-results and error states — delegates to the shared state views
/// (style guide §5.7) with the assistant's mobile-density rows.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/widgets/glass_skeleton.dart'
    show
        GlassSkeletonBlock,
        GlassSkeletonLine,
        GlassSkeletonPulse,
        glassSkeletonInkOf;
import 'package:qcopy_app/presentation/shared/widgets/qcopy_state_views.dart';

/// Loading skeleton with a looping shimmer fade.
class AssistantSkeleton extends StatelessWidget {
  /// Creates the skeleton.
  const AssistantSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return QCopySkeletonList(
      rowCount: 6,
      rowHeight: QCopyCompactDimens.listItemHeight,
      leadingSize: QCopyCompactDimens.thumbSize,
      thumbnail: true,
    );
  }
}

/// First-run empty state.
class AssistantEmptyPlaceholder extends StatelessWidget {
  /// Creates the placeholder.
  const AssistantEmptyPlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return QCopyEmptyState(
      icon: Icons.content_paste_off_outlined,
      title: l10n.emptyTitle,
      description: l10n.emptyBody,
    );
  }
}

/// Search/filter produced nothing.
class AssistantNoResultsPlaceholder extends StatelessWidget {
  /// Creates the placeholder.
  const AssistantNoResultsPlaceholder({required this.onClear, super.key});

  /// Resets query + filters.
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return QCopyNoResultsState(
      icon: Icons.search_off,
      message: l10n.noResultsTitle,
      actionLabel: l10n.noResultsClear,
      onAction: onClear,
    );
  }
}

/// Cache read failure.
class AssistantErrorPlaceholder extends StatelessWidget {
  /// Creates the placeholder.
  const AssistantErrorPlaceholder({required this.onRetry, super.key});

  /// Re-runs the cache load.
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return QCopyErrorState(
      icon: Icons.cloud_off_outlined,
      message: l10n.errorTitle,
      actionLabel: l10n.errorRetry,
      onRetry: onRetry,
    );
  }
}

/// Phone-shell loading skeleton (2026-12-19 用户要求「列表加载增加骨架屏」):
/// bubble-shaped placeholders where the transcript's bubbles land — incoming
/// on the left, outgoing on the right (kit `.msg.in` / `.msg.out`), each
/// with its meta bar under it.
///
/// It FILLS the height it is given (2026-12-20 用户反馈「骨骼屏动效只有 3/4
/// 左右的高度」): a fixed handful of bubbles only reached three quarters of
/// the transcript zone. The repeating pattern below is laid out until the
/// next bubble would no longer fit; a remainder smaller than one bubble is
/// spread between the bubbles, so the column always reaches the bottom.
class MobileChatSkeleton extends StatelessWidget {
  /// Creates the skeleton.
  const MobileChatSkeleton({super.key});

  /// (width fraction, text lines, incoming) of the repeating pattern.
  static const List<(double, int, bool)> _pattern = [
    (0.62, 1, true),
    (0.38, 1, false),
    (0.72, 3, true),
    (0.46, 1, false),
    (0.58, 2, true),
    (0.34, 1, false),
    (0.52, 2, true),
  ];

  /// Upper bound on the bubbles one screen may hold (a sanity cap).
  static const int _maxBubbles = 60;

  /// The bubbles that fit [height], and whether a remainder is left to
  /// spread between them. An unbounded height gets one run of the pattern.
  static ({List<(double, int, bool)> items, bool spread}) fit(double? height) {
    if (height == null || !height.isFinite) {
      return (items: _pattern, spread: false);
    }
    final items = <(double, int, bool)>[];
    var used = 0.0;
    for (var i = 0; i < _maxBubbles; i++) {
      final spec = _pattern[i % _pattern.length];
      final extent = _BubblePlaceholder.heightOf(spec.$2);
      if (items.isNotEmpty && used + extent > height) break;
      items.add(spec);
      used += extent;
    }
    return (
      items: items,
      spread: items.length > 1 && used < height,
    );
  }

  @override
  Widget build(BuildContext context) {
    return GlassSkeletonPulse(
      child: (context, _) => LayoutBuilder(
        builder: (context, constraints) {
          final fitted = fit(constraints.maxHeight);
          return Padding(
            key: const Key('mobile_chat_skeleton'),
            padding: const EdgeInsets.symmetric(
              horizontal: QCopyGlassDimens.mobileChatSide,
            ),
            child: Column(
              // The sub-bubble remainder rides the gaps, so the last
              // bubble sits at the bottom of the zone like a full transcript.
              mainAxisAlignment: fitted.spread
                  ? MainAxisAlignment.spaceBetween
                  : MainAxisAlignment.start,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (width, lines, incoming) in fitted.items)
                  _BubblePlaceholder(
                    widthFactor: width,
                    lines: lines,
                    incoming: incoming,
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _BubblePlaceholder extends StatelessWidget {
  const _BubblePlaceholder({
    required this.widthFactor,
    required this.lines,
    required this.incoming,
  });

  final double widthFactor;
  final int lines;
  final bool incoming;

  // The metrics of [build] — the fitter needs them before laying out.
  static const double _bubblePadV = QCopySpacing.space2 + 2;
  static const double _lineHeight = 12;
  static const double _lineGap = 6;
  static const double _metaGap = 4;
  static const double _metaHeight = 9;

  /// Vertical extent of a placeholder with [lines] text lines: the bubble
  /// (padding + lines), its meta bar and the gap to the next bubble.
  static double heightOf(int lines) =>
      2 * _bubblePadV +
      lines * _lineHeight +
      (lines - 1) * _lineGap +
      _metaGap +
      _metaHeight +
      QCopySpacing.space2;

  @override
  Widget build(BuildContext context) {
    const radius = 18.0;
    const tail = 6.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: QCopySpacing.space2),
      child: Column(
        crossAxisAlignment:
            incoming ? CrossAxisAlignment.start : CrossAxisAlignment.end,
        children: [
          FractionallySizedBox(
            alignment: incoming
                ? AlignmentDirectional.centerStart
                : AlignmentDirectional.centerEnd,
            widthFactor: widthFactor,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: QCopySpacing.space4 - 2,
                vertical: _bubblePadV,
              ),
              decoration: BoxDecoration(
                color: glassSkeletonInkOf(context),
                borderRadius: incoming
                    ? const BorderRadius.only(
                        topLeft: Radius.circular(radius),
                        topRight: Radius.circular(radius),
                        bottomLeft: Radius.circular(tail),
                        bottomRight: Radius.circular(radius),
                      )
                    : const BorderRadius.only(
                        topLeft: Radius.circular(radius),
                        topRight: Radius.circular(radius),
                        bottomRight: Radius.circular(tail),
                        bottomLeft: Radius.circular(radius),
                      ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < lines; i++) ...[
                    if (i > 0) const SizedBox(height: _lineGap),
                    // The last line of a bubble trails off early.
                    GlassSkeletonLine(
                      widthFactor: i == lines - 1 && lines > 1 ? 0.55 : 1,
                      height: _lineHeight,
                      radius: 4,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: _metaGap),
          // Meta bar (sender · time) hugs the bubble's tail side.
          Align(
            alignment: incoming
                ? AlignmentDirectional.centerStart
                : AlignmentDirectional.centerEnd,
            child: const GlassSkeletonBlock(width: 56, height: _metaHeight),
          ),
        ],
      ),
    );
  }
}

/// Phone search-page skeleton (2026-12-22 用户要求「搜索页面你需要做骨骼屏
/// 动效」): result-row placeholders where the search page's rows land —
/// icon dot, title bar, meta bar (kit `.sp-body` shape, the dedicated
/// mobile search page's list).
///
/// It FILLS the height it is given (the chat skeleton's 2026-12-20 rule
/// 「骨骼要占满列表高度」): rows repeat until the next one would not fit, and
/// the remainder spreads between them.
class MobileSearchSkeleton extends StatelessWidget {
  /// Creates the skeleton.
  const MobileSearchSkeleton({super.key});

  /// Title-bar width factors of the repeating row pattern.
  static const List<double> _titleFactors = [0.62, 0.45, 0.7, 0.38, 0.55, 0.5];

  static const double _padV = 10;
  static const double _titleHeight = 14;
  static const double _lineGap = 4;
  static const double _metaHeight = 10;
  static const double _iconSize = 20;

  /// Vertical extent of one row placeholder.
  static double get _rowExtent =>
      2 * _padV + _titleHeight + _lineGap + _metaHeight;

  /// Sanity cap on rows one screen may hold.
  static const int _maxRows = 40;

  @override
  Widget build(BuildContext context) {
    return GlassSkeletonPulse(
      child: (context, ink) => LayoutBuilder(
        builder: (context, constraints) {
          final height = constraints.maxHeight;
          final rows = height.isFinite && height > 0
              ? (height / _rowExtent).floor().clamp(1, _maxRows)
              : 6;
          final spread =
              height.isFinite && rows > 1 && rows * _rowExtent < height;
          return Padding(
            key: const Key('mobile_search_skeleton'),
            padding: const EdgeInsets.only(top: QCopySpacing.space1),
            child: Column(
              mainAxisAlignment: spread
                  ? MainAxisAlignment.spaceBetween
                  : MainAxisAlignment.start,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < rows; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: _padV),
                    child: Row(
                      children: [
                        GlassSkeletonBlock(
                          width: _iconSize,
                          height: _iconSize,
                          radius: 6,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              GlassSkeletonLine(
                                widthFactor: _titleFactors[i % _titleFactors.length],
                                height: _titleHeight,
                                radius: 4,
                              ),
                              const SizedBox(height: _lineGap),
                              GlassSkeletonLine(
                                widthFactor: 0.35,
                                height: _metaHeight,
                                radius: 4,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
