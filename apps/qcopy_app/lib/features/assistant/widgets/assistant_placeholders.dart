/// T-31 UE placeholders (UI design §3): loading skeleton, first-run empty,
/// no-results and error states.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Loading skeleton with a looping shimmer fade.
class AssistantSkeleton extends StatefulWidget {
  /// Creates the skeleton.
  const AssistantSkeleton({super.key});

  @override
  State<AssistantSkeleton> createState() => _AssistantSkeletonState();
}

class _AssistantSkeletonState extends State<AssistantSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shimmer = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _shimmer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).colorScheme.surfaceContainerHighest;
    return FadeTransition(
      opacity: Tween<double>(begin: 0.45, end: 1.0).animate(
        CurvedAnimation(parent: _shimmer, curve: Curves.easeInOut),
      ),
      child: ListView.builder(
        itemCount: 6,
        physics: const NeverScrollableScrollPhysics(),
        itemBuilder: (context, index) => SizedBox(
          height: QCopyCompactDimens.listItemHeight,
          child: Row(
            children: [
              const SizedBox(width: QCopySpacing.space4),
              Container(
                width: QCopyCompactDimens.thumbSize,
                height: QCopyCompactDimens.thumbSize,
                decoration: BoxDecoration(
                  color: base,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(QCopyRadius.md),
                  ),
                ),
              ),
              const SizedBox(width: QCopySpacing.space3),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 220,
                    height: QCopyTypographyCompact.titleMd,
                    color: base,
                  ),
                  const SizedBox(height: QCopySpacing.space2),
                  Container(
                    width: 140,
                    height: QCopyTypographyCompact.bodySm,
                    color: base,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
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
    final theme = Theme.of(context);
    return _Centered(
      icon: Icons.content_paste_off_outlined,
      title: l10n.emptyTitle,
      body: l10n.emptyBody,
      titleColor: theme.colorScheme.onSurface,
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
    final theme = Theme.of(context);
    return _Centered(
      icon: Icons.search_off,
      title: l10n.noResultsTitle,
      titleColor: theme.colorScheme.onSurface,
      action: OutlinedButton(
        onPressed: onClear,
        child: Text(l10n.noResultsClear),
      ),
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
    return _Centered(
      icon: Icons.cloud_off_outlined,
      title: l10n.errorTitle,
      titleColor: Theme.of(context).colorScheme.error,
      action: FilledButton(
        onPressed: onRetry,
        child: Text(l10n.errorRetry),
      ),
    );
  }
}

class _Centered extends StatelessWidget {
  const _Centered({
    required this.icon,
    required this.title,
    required this.titleColor,
    this.body,
    this.action,
  });

  final IconData icon;
  final String title;
  final Color titleColor;
  final String? body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon,
              size: QCopySpacing.space10, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(height: QCopySpacing.space4),
          Text(
            title,
            style: TextStyle(
              fontSize: QCopyTypographyCompact.titleMd,
              fontWeight: FontWeight.w600,
              color: titleColor,
            ),
          ),
          if (body != null) ...[
            const SizedBox(height: QCopySpacing.space2),
            Text(
              body!,
              style: TextStyle(
                fontSize: QCopyTypographyCompact.bodySm,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (action != null) ...[
            const SizedBox(height: QCopySpacing.space4),
            action!,
          ],
        ],
      ),
    );
  }
}
