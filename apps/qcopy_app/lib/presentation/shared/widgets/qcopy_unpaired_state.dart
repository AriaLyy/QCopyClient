/// Shared unpaired placeholder (桌面端允许未配对).
///
/// The desktop treats the unpaired graph as a legitimate state: the tray
/// surfaces (chat / files / summary popup) stay reachable and must not
/// disguise the missing pairing as a 「本地数据读取失败」 cache error. This
/// view names the actual situation and offers the ONE next action — pair.
///
/// Thrown-by seam: [StoreUnavailableError] (`unpaired: true`) from the
/// store-ready providers; surfaces branch on it before falling back to
/// their retryable error placeholder.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_state_views.dart';

/// "Not paired yet" state with a 去配对 action.
class QCopyUnpairedState extends StatelessWidget {
  /// Creates the state view.
  const QCopyUnpairedState({required this.onPair, super.key});

  /// Opens the pairing guide (surface-specific: the chat/files pages push
  /// `Routes.pairingGuide` on their own navigator; the summary popup emits
  /// a window intent so the MAIN window takes the guide).
  final VoidCallback onPair;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return QCopyErrorState(
      icon: Icons.link_off_outlined,
      message: l10n.unpairedMessage,
      actionLabel: l10n.unpairedAction,
      onRetry: onPair,
    );
  }
}
