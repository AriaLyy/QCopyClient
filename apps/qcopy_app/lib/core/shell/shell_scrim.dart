/// The rail half of a page-level popup's mask (2026-10-25 revision).
///
/// A half-screen preview popup opens INSIDE the page (the Navigator's
/// content area), so its scrim can only dim that area — the left rail is a
/// sibling of the Navigator in `QCopyDesktopShell` and would stay bright.
/// Rather than hoisting every popup body into the shell (which would hand the
/// shell page-owned state), the page publishes this handle while its popup is
/// open and the rail paints the matching segment over itself: same
/// [QCopyColors.scrim] token, adjacent rects, one continuous mask.
///
/// Tapping the rail segment runs [onTap] — the page owns what closing means
/// (clear its selection, drop its gallery), the shell only forwards the tap.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// An open page-level popup asking the shell to dim beside it.
class ShellScrim {
  /// Constructs the handle. [onTap] is the page's own close action.
  const ShellScrim({required this.onTap});

  /// Dismiss the popup (rail-segment tap).
  final VoidCallback onTap;
}

/// The live mask request; null = nothing is dimming the rail.
///
/// NOT autoDispose: the rail watches this on every band, and an autoDispose
/// provider leaves Riverpod's expiry timer pending when the tree goes away —
/// which trips `flutter_test`'s timersPending invariant in the shell QA
/// suite. The page that opened a popup clears the handle from its `dispose`
/// instead (it never watches the provider, so writing it there is legal).
final shellScrimProvider = StateProvider<ShellScrim?>((ref) => null);

/// The rail's mask segment — a zero-size box while no popup is open, so it
/// never joins the layout or eats a hit.
class ShellScrimLayer extends ConsumerWidget {
  /// Constructs the layer.
  const ShellScrimLayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scrim = ref.watch(shellScrimProvider);
    if (scrim == null) return const SizedBox.shrink();
    return Positioned.fill(
      child: GestureDetector(
        key: const Key('shell_rail_scrim'),
        behavior: HitTestBehavior.opaque,
        onTap: scrim.onTap,
        child: ColoredBox(
          color: QCopyColors.scrim(Theme.of(context).brightness),
        ),
      ),
    );
  }
}
