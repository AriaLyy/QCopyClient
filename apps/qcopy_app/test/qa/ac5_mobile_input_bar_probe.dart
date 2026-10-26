// AC5 mobile zero-regression probe (scheme E audit, 2026-10) — written by QA.
//
// Pins the PRD hard constraint AC5 ("手机端（原移动布局）行为与改造前一致，无
// 回归") on the chat input bar. Round-1 audit found the P0-7 upload bar
// replacing the legacy "+" sheet UNCONDITIONALLY (mobile behaviour change,
// routed to Engineer). The round-2 fix branches INSIDE the widget on the
// window width: < kQCopyShellNarrowBreakpoint (480) → the pre-scheme-E
// "+" → modal-bottom-sheet composer, restored verbatim; ≥ 480 → the
// persistent upload bar. Width-only, matching the shell's sub-480 rule
// (host-independent `none` band below 480).
//
// This probe pins BOTH sides of that boundary on a touch host (no
// debugDefaultTargetPlatformOverride → non-desktop host, i.e. a phone):
//   * 360 / 479 dp → legacy composer: "+" entry present, upload-bar chrome
//     absent, and the sheet offers 发送文件 / 发送图片;
//   * 480 / 640 dp → upload bar exactly at the shell's narrow breakpoint
//     (tier-consistent with resolveShellMode crossing `none` at 480).
//
// KNOWN RESIDUAL EDGE (documented, accepted by team-lead): the branch is
// width-only, so a phone HOST at 480–639 dp (large phone in landscape)
// renders the upload bar while resolveShellMode keeps `none` for that band
// on a phone host. Portrait phones — the AC5 target — are fully pinned
// below; the gap-band divergence is reported as a known issue.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_input_bar.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

void main() {
  group('AC5 probe: chat composer on a phone (touch host)', () {
    /// Pumps the composer at [width]×640 without overriding the target
    /// platform — the host resolves to non-desktop, i.e. a phone.
    Future<void> pumpPhoneBar(WidgetTester tester, double width) async {
      tester.view.physicalSize = Size(width, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: AssistantInputBar(
                onSend: (_) {},
                onSendImages: (_) {},
                onSendFiles: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    void expectLegacyPhoneComposer() {
      expect(
        find.byKey(const Key('assistant_attach_menu')),
        findsOneWidget,
        reason: 'AC5 zero-regression: a phone keeps the pre-2026-10 '
            '"+" → modal-bottom-sheet attach entry',
      );
      expect(
        find.byKey(const Key('assistant_upload_file_button')),
        findsNothing,
        reason: 'AC5 zero-regression: the P0-7 persistent upload bar is a '
            'desktop/tablet surface (PRD scope) and must not replace the '
            'phone composer',
      );
      expect(
        find.byKey(const Key('assistant_upload_button')),
        findsNothing,
        reason: 'AC5 zero-regression: the「上传」FilledButton is upload-bar '
            'chrome, not the legacy phone send control',
      );
    }

    void expectUploadBar() {
      expect(
        find.byKey(const Key('assistant_upload_file_button')),
        findsOneWidget,
        reason: 'P0-7: at ≥480 the persistent upload bar stands (file '
            'button + input + 上传), tier-consistent with the shell leaving '
            'its none band at the same breakpoint',
      );
      expect(find.byKey(const Key('assistant_upload_button')), findsOneWidget);
      expect(
        find.byKey(const Key('assistant_attach_menu')),
        findsNothing,
        reason: 'the legacy "+" entry is phone-band-only',
      );
    }

    testWidgets('360×640: the legacy "+" composer stays (AC5)', (tester) async {
      await pumpPhoneBar(tester, 360);
      expectLegacyPhoneComposer();
    });

    testWidgets('360×640: "+" opens the legacy 发送文件/发送图片 sheet',
        (tester) async {
      await pumpPhoneBar(tester, 360);
      await tester.tap(find.byKey(const Key('assistant_attach_menu')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('assistant_sheet_send_file')),
        findsOneWidget,
        reason: 'the restored phone sheet offers the two legacy entries',
      );
      expect(find.byKey(const Key('assistant_sheet_send_image')),
          findsOneWidget);
    });

    testWidgets('479×640: still the legacy composer (band edge below)',
        (tester) async {
      await pumpPhoneBar(tester, 479);
      expectLegacyPhoneComposer();
    });

    testWidgets('480×640: the upload bar takes over exactly at the breakpoint',
        (tester) async {
      await pumpPhoneBar(tester, 480);
      expectUploadBar();
    });

    testWidgets('640×640: the upload bar stands in the tablet band',
        (tester) async {
      await pumpPhoneBar(tester, 640);
      expectUploadBar();
    });
  });

  group('AC5 probe: shell/composer tier consistency', () {
    test('the composer branch point equals the shell none-band edge', () {
      // kQCopyShellNarrowBreakpoint is the single source both sides branch
      // on; pin the value so the two tiers can never drift apart silently.
      expect(kQCopyShellNarrowBreakpoint, 480);
      expect(resolveShellMode(479, isDesktopHost: false),
          QCopyShellMode.none);
      expect(resolveShellMode(480, isDesktopHost: false),
          QCopyShellMode.none);
      expect(resolveShellMode(480, isDesktopHost: true),
          QCopyShellMode.iconRail);
    });
  });
}
