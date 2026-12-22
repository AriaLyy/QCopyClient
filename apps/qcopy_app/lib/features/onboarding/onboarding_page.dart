/// First-launch animated onboarding (2026-11 方案A「三幕滑动」).
///
/// The startup gate routes unpaired launches here instead of straight into
/// the pairing guide: four pages tell the user what QCopy is (LAN-only,
/// hub on their own NAS) and how pairing works, then the primary CTA hands
/// off to [Routes.pairingGuide]. The page never pairs by itself and keeps
/// no state — once paired the gate stops landing here, so there is no
/// "seen" flag to persist.
///
/// Visual system: everything consumes QCopyTheme roles / QCopyColors tokens
/// (AC-T25-3 — no hardcoded hex). Scene animations run on repeating
/// controllers and degrade to static compositions when the platform asks
/// for reduced motion.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/features/onboarding/widgets/onboarding_scenes.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

/// Above this width the slide switches to the two-column desktop layout
/// (caption left, art right). The desktop window is 1180×760
/// (`_kDefaultWindowSize` in main.dart); the phone canvas is 390 wide.
const double _kWideBreakpoint = 720;

/// Number of onboarding pages (three story pages + the ready page).
const int _kPageCount = 4;

/// The first-launch onboarding carousel.
class OnboardingPage extends StatefulWidget {
  /// Creates the onboarding page.
  const OnboardingPage({super.key});

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final PageController _pageController = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  bool get _onLastPage => _page == _kPageCount - 1;

  void _goTo(int index) {
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (!(_pageController.hasClients)) {
      setState(() => _page = index.clamp(0, _kPageCount - 1));
      return;
    }
    if (reduceMotion) {
      _pageController.jumpToPage(index);
    } else {
      _pageController.animateToPage(
        index,
        duration: QCopyMotion.normal,
        curve: QCopyMotion.easeOut,
      );
    }
  }

  /// Both CTAs land on the guide's discovery step; the page itself has no
  /// pairing logic.
  void _enterGuide() {
    Navigator.of(context).pushReplacementNamed(Routes.pairingGuide);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    final pages = <Widget>[
      _Slide(
        animate: !reduceMotion,
        title: l10n.onboardingS1Title,
        body: l10n.onboardingS1Body,
        art: SyncScene(animate: !reduceMotion),
      ),
      _Slide(
        animate: !reduceMotion,
        title: l10n.onboardingS2Title,
        body: l10n.onboardingS2Body,
        art: HubScene(animate: !reduceMotion),
      ),
      _Slide(
        animate: !reduceMotion,
        title: l10n.onboardingS3Title,
        body: l10n.onboardingS3Body,
        art: ScanScene(animate: !reduceMotion),
      ),
      _Slide(
        animate: !reduceMotion,
        title: l10n.onboardingS4Title,
        body: l10n.onboardingS4Body,
        art: const ReadyScene(),
      ),
    ];

    return Scaffold(
      // 液态玻璃 B (focus shell): on the shell bands the slides sit directly
      // on the focus glass — transparent; the phone band keeps the legacy
      // opaque window (zero regression).
      backgroundColor: QCopyShellScope.modeOf(context) != QCopyShellMode.none
          ? Colors.transparent
          : (theme.brightness == Brightness.light
              ? QCopyColors.bgWindowLight
              : QCopyColors.bgWindowDark),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top bar: 跳过 jumps to the ready page (the CTA row stays the
            // only way out), so the user still sees the two prerequisites.
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: QCopySpacing.space2,
                ),
                child: AnimatedOpacity(
                  duration: QCopyMotion.fast,
                  opacity: _onLastPage ? 0 : 1,
                  child: TextButton(
                    onPressed: _onLastPage ? null : () => _goTo(_kPageCount - 1),
                    child: Text(l10n.onboardingSkip),
                  ),
                ),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                itemCount: _kPageCount,
                onPageChanged: (index) => setState(() => _page = index),
                itemBuilder: (context, index) => pages[index],
              ),
            ),
            _Footer(
              page: _page,
              onPageSelected: _goTo,
              onPrimary: _enterGuide,
              onSecondary: _enterGuide,
            ),
          ],
        ),
      ),
    );
  }
}

/// One story page: caption + animated art, side by side on wide windows.
class _Slide extends StatelessWidget {
  const _Slide({
    required this.animate,
    required this.title,
    required this.body,
    required this.art,
  });

  final bool animate;
  final String title;
  final String body;
  final Widget art;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final caption = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: theme.textTheme.headlineSmall),
        SizedBox(height: QCopySpacing.space2),
        Text(
          body,
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );

    // The breakpoint reads the SLIDE's own width, not the window's: shells
    // and viewports can squeeze the content area well below the window size.
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= _kWideBreakpoint;
        if (wide) {
          return Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: QCopySpacing.space10,
              vertical: QCopySpacing.space6,
            ),
            child: Row(
              children: [
                Expanded(flex: 5, child: caption),
                const SizedBox(width: QCopySpacing.space10),
                Expanded(flex: 6, child: Center(child: art)),
              ],
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space6),
          child: Column(
            children: [
              Expanded(child: Center(child: art)),
              Padding(
                padding: const EdgeInsets.only(bottom: QCopySpacing.space6),
                child: caption,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Dots + action row + footnote, shared across pages.
class _Footer extends StatelessWidget {
  const _Footer({
    required this.page,
    required this.onPageSelected,
    required this.onPrimary,
    required this.onSecondary,
  });

  final int page;
  final ValueChanged<int> onPageSelected;
  final VoidCallback onPrimary;
  final VoidCallback onSecondary;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final onLast = page == _kPageCount - 1;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        QCopySpacing.space6,
        QCopySpacing.space2,
        QCopySpacing.space6,
        QCopySpacing.space8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < _kPageCount; i++)
                GestureDetector(
                  key: ValueKey('onboarding-dot-$i'),
                  onTap: () => onPageSelected(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: QCopySpacing.space1,
                    ),
                    child: AnimatedContainer(
                      duration: QCopyMotion.normal,
                      curve: QCopyMotion.easeOut,
                      width: i == page ? 22 : 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: i == page
                            ? theme.colorScheme.primary
                            : theme.colorScheme.outline,
                        borderRadius: BorderRadius.circular(QCopyRadius.pill),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          SizedBox(height: QCopySpacing.space5),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  key: const ValueKey('onboarding-cta-primary'),
                  onPressed: onPrimary,
                  child: Text(
                    onLast ? l10n.onboardingCtaStart : l10n.onboardingCtaScan,
                  ),
                ),
              ),
              AnimatedOpacity(
                duration: QCopyMotion.fast,
                opacity: onLast ? 0 : 1,
                child: IgnorePointer(
                  ignoring: onLast,
                  child: TextButton(
                    onPressed: onSecondary,
                    child: Text(l10n.onboardingCtaManual),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: QCopySpacing.space3),
          Text(
            onLast ? l10n.onboardingFootDone : l10n.onboardingFootHub,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
