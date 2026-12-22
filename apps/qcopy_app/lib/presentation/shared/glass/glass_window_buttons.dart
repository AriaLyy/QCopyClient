/// Custom window controls (自绘标题栏窗口按钮, B-final).
///
/// Two specs from the design:
///  * [GlassTitleWindowButtons] — the round 30×30 trio embedded at the right
///    end of the unified title bar (kit `.winbtns .wb`; close hover
///    `#E81123`).
///  * [GlassWin32WindowButtons] — the full-height 46×48 Win32 trio shown on
///    focus pages (pairing / onboarding / revoked / viewer), hover white
///    `rgba(255,255,255,.10)`, close hover `#E5484D` (B-final CSS).
///
/// Both drive `window_manager`: minimize / maximize-toggle / close. Close
/// respects the resident semantics — `preventClose` is armed in `main.dart`,
/// so `close()` fires onWindowClose, which hides to tray (or really quits
/// per the user's 设置 choice). No new window logic here.
library;

import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Shared window-control behaviour.
mixin GlassWindowControlActions {
  /// Minimizes the window.
  Future<void> minimizeWindow() async {
    try {
      await windowManager.minimize();
    } on Object {
      // Headless / unsupported.
    }
  }

  /// Toggles maximize.
  Future<void> toggleMaximizeWindow() async {
    try {
      if (await windowManager.isMaximized()) {
        await windowManager.unmaximize();
      } else {
        await windowManager.maximize();
      }
    } on Object {
      // Headless / unsupported.
    }
  }

  /// Close honours the resident semantics armed in main.dart
  /// (preventClose → hide to tray / real quit per settings).
  Future<void> closeWindow() async {
    try {
      await windowManager.close();
    } on Object {
      // Headless / unsupported.
    }
  }
}

/// Hover-reactive glyph colouring shared by both button specs: the glyph
/// swaps to [hoverColor] while the pointer is over the control.
class HoverGlyph extends StatefulWidget {
  /// Constructs the hover glyph.
  const HoverGlyph({
    required this.size,
    required this.painter,
    required this.baseColor,
    this.hoverColor,
    super.key,
  });

  /// Glyph square side.
  final double size;

  /// The glyph painter (re-painted with the active colour).
  final CustomPainter Function(Color color) painter;

  /// Idle colour.
  final Color baseColor;

  /// Hover colour; null keeps [baseColor] (min/max on the round spec keep
  /// the base colour and rely on the button's own hover wash).
  final Color? hoverColor;

  @override
  State<HoverGlyph> createState() => _HoverGlyphState();
}

class _HoverGlyphState extends State<HoverGlyph> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final active =
        _hovering && widget.hoverColor != null ? widget.hoverColor! : widget.baseColor;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: widget.painter(active),
      ),
    );
  }
}

/// The round 30×30 trio (kit.css `.winbtns .wb`).
class GlassTitleWindowButtons extends StatelessWidget
    with GlassWindowControlActions {
  /// Constructs the trio.
  const GlassTitleWindowButtons({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final light = theme.brightness == Brightness.light;
    final dim = QCopyGlassDimens.titleButtonSize;
    final idleColor = scheme.onSurfaceVariant;

    Widget button({
      required Widget child,
      required String tooltip,
      required Future<void> Function() onTap,
      required String testKey,
      bool close = false,
    }) {
      return Semantics(
        button: true,
        label: tooltip,
        child: Material(
          key: Key(testKey),
          color: Colors.transparent,
          child: InkWell(
            customBorder: const CircleBorder(),
            hoverColor: close
                ? QCopyGlassColors.closeHoverKit
                : (light
                    ? QCopyGlassColors.hoverLight
                    : QCopyGlassColors.hoverDark),
            onTap: onTap,
            child: SizedBox(width: dim, height: dim, child: Center(child: child)),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(
          tooltip: '最小化',
          testKey: 'win_btn_minimize',
          onTap: minimizeWindow,
          child: HoverGlyph(
            size: 13,
            baseColor: idleColor,
            painter: (color) => _LineGlyph(color: color, kind: _GlyphKind.min),
          ),
        ),
        button(
          tooltip: '最大化',
          testKey: 'win_btn_maximize',
          onTap: toggleMaximizeWindow,
          child: HoverGlyph(
            size: 11,
            baseColor: idleColor,
            painter: (color) => _LineGlyph(color: color, kind: _GlyphKind.square),
          ),
        ),
        button(
          tooltip: '关闭（最小化到托盘）',
          testKey: 'win_btn_close',
          onTap: closeWindow,
          close: true,
          child: HoverGlyph(
            size: 13,
            baseColor: idleColor,
            hoverColor: Colors.white,
            painter: (color) => _LineGlyph(color: color, kind: _GlyphKind.close),
          ),
        ),
      ],
    );
  }
}

/// The full-height 46×48 Win32 trio (B-final `.vB .fwin .wb`).
class GlassWin32WindowButtons extends StatelessWidget
    with GlassWindowControlActions {
  /// Constructs the trio.
  const GlassWin32WindowButtons({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final width = QCopyGlassDimens.win32ButtonWidth;
    final height = QCopyGlassDimens.win32ButtonHeight;
    final idleColor = scheme.onSurfaceVariant;

    Widget button({
      required Widget child,
      required String tooltip,
      required Future<void> Function() onTap,
      required String testKey,
      bool close = false,
    }) {
      return Semantics(
        button: true,
        label: tooltip,
        child: Material(
          key: Key(testKey),
          color: Colors.transparent,
          child: InkWell(
            hoverColor: close
                ? QCopyGlassColors.closeHoverWin32
                : QCopyGlassColors.winBtnHover,
            onTap: onTap,
            child: SizedBox(
              width: width,
              height: height,
              child: Center(child: child),
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(
          tooltip: '最小化',
          testKey: 'win32_btn_minimize',
          onTap: minimizeWindow,
          child: HoverGlyph(
            size: 11,
            baseColor: idleColor,
            hoverColor: Colors.white,
            painter: (color) => _LineGlyph(
              color: color,
              kind: _GlyphKind.min,
              strokeScale: 1.3 / 1.35,
            ),
          ),
        ),
        button(
          tooltip: '最大化',
          testKey: 'win32_btn_maximize',
          onTap: toggleMaximizeWindow,
          child: HoverGlyph(
            size: 11,
            baseColor: idleColor,
            hoverColor: Colors.white,
            painter: (color) => _LineGlyph(color: color, kind: _GlyphKind.square),
          ),
        ),
        button(
          tooltip: '关闭（最小化到托盘）',
          testKey: 'win32_btn_close',
          onTap: closeWindow,
          close: true,
          child: HoverGlyph(
            size: 11,
            baseColor: idleColor,
            hoverColor: Colors.white,
            painter: (color) => _LineGlyph(color: color, kind: _GlyphKind.close),
          ),
        ),
      ],
    );
  }
}

enum _GlyphKind { min, square, close }

/// The line glyphs (kit stroke icons; the Win32 spec uses the 10×10 unit
/// paths from the B-final HTML).
class _LineGlyph extends CustomPainter {
  _LineGlyph({
    required this.color,
    required this.kind,
    this.strokeScale = 1,
  });

  final Color color;
  final _GlyphKind kind;
  final double strokeScale;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (kind) {
      case _GlyphKind.min:
        // kit `ic('min')`: M5 12h14 in a 24-view.
        paint.strokeWidth = 1.75 * strokeScale * (size.width / 24) * 1.2;
        canvas.drawLine(
          Offset(size.width * 5 / 24, size.height * 12 / 24),
          Offset(size.width * 19 / 24, size.height * 12 / 24),
          paint,
        );
      case _GlyphKind.square:
        // Win32 maximize: rect 0.7,0.7 8.6×8.6 r1.2 in a 10-view.
        paint.strokeWidth = 1.25 / 11 * size.width;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              size.width * 0.7 / 10,
              size.height * 0.7 / 10,
              size.width * 8.6 / 10,
              size.height * 8.6 / 10,
            ),
            Radius.circular(size.width * 1.2 / 10),
          ),
          paint,
        );
      case _GlyphKind.close:
        paint.strokeWidth = 1.35 / 11 * size.width;
        final p = Path()
          ..moveTo(size.width * 0.6 / 10, size.height * 0.6 / 10)
          ..lineTo(size.width * 9.4 / 10, size.height * 9.4 / 10)
          ..moveTo(size.width * 9.4 / 10, size.height * 0.6 / 10)
          ..lineTo(size.width * 0.6 / 10, size.height * 9.4 / 10);
        canvas.drawPath(p, paint);
    }
  }

  @override
  bool shouldRepaint(_LineGlyph oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.kind != kind ||
      oldDelegate.strokeScale != strokeScale;
}

/// Whether the current desktop host mounts the custom window controls.
bool get customWindowControlsSupported =>
    Platform.isWindows || Platform.isMacOS;
