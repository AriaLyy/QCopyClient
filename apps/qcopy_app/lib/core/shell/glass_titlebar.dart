import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'package:qcopy_app/core/shell/window_control.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/icons/lucide_icons.dart';

/// The unified title bar (T-10, design 红区/黄区): the whole strip is the
/// window drag handle (double-click = maximize toggle), the page title and
/// status sit at the left, the window buttons (最小化 / 最大化 / 关闭) at
/// the right end — 关闭 hovers red, the others hover invert.
///
/// The shell renders this bar INSIDE the glass panel above the page pane;
/// the ⌘K staged strip renders full-bleed WITHOUT this bar (Paste 版式).
class GlassTitleBar extends StatefulWidget {
  /// Creates the bar; [controller] is injectable for tests (DIP over
  /// window_manager). [status], when given, renders between title and
  /// buttons (e.g. the connection chip).
  const GlassTitleBar({
    super.key,
    required this.title,
    required this.controller,
    this.status,
  });

  final String title;
  final WindowControl controller;
  final Widget? status;

  @override
  State<GlassTitleBar> createState() => _GlassTitleBarState();
}

class _GlassTitleBarState extends State<GlassTitleBar> {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      // The shell sits ABOVE the Navigator (MaterialApp.builder) — no
      // Material ancestor exists there; the bar carries its own.
      color: Colors.transparent,
      child: SizedBox(
        height: 48,
        child: DragToMoveArea(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 18),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    widget.title,
                    style: TextStyle(
                      fontSize: QCopyTypography.titleLg,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface.withValues(alpha: .85),
                    ),
                  ),
                ),
              ),
              if (widget.status != null)
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Center(child: widget.status!),
                ),
              const Spacer(),
              _WindowButtons(controller: widget.controller),
            ],
          ),
        ),
      ),
    );
  }
}

class _WindowButtons extends StatefulWidget {
  const _WindowButtons({required this.controller});

  final WindowControl controller;

  @override
  State<_WindowButtons> createState() => _WindowButtonsState();
}

/// Direct-listening stateful row (the fork's ValueListenableBuilder defers
/// semantics in tests — observed 2026-12-15): subscribes in initState and
/// rebuilds via setState, no framework VLB in the path.
class _WindowButtonsState extends State<_WindowButtons> {
  bool _maximized = false;

  @override
  void initState() {
    super.initState();
    widget.controller.maximized.addListener(_onMaximizedChanged);
    _maximized = widget.controller.maximized.value;
  }

  @override
  void didUpdateWidget(covariant _WindowButtons oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.maximized.removeListener(_onMaximizedChanged);
      widget.controller.maximized.addListener(_onMaximizedChanged);
      _maximized = widget.controller.maximized.value;
    }
  }

  void _onMaximizedChanged() {
    if (mounted) setState(() => _maximized = widget.controller.maximized.value);
  }

  @override
  void dispose() {
    widget.controller.maximized.removeListener(_onMaximizedChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _WinButton(
          key: const Key('titlebar_max'),
          tooltip: _maximized ? '还原' : '最大化',
          icon: 'max',
          onTap: widget.controller.toggleMaximize,
        ),
        _WinButton(
          key: const Key('titlebar_min'),
          tooltip: '最小化',
          icon: 'min',
          onTap: widget.controller.minimize,
        ),
        _WinButton(
          key: const Key('titlebar_close'),
          tooltip: '关闭',
          icon: 'x',
          danger: true,
          onTap: widget.controller.close,
        ),
      ],
    );
  }
}

class _WinButton extends StatefulWidget {
  const _WinButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.danger = false,
  });

  final String tooltip;
  final String icon;
  final VoidCallback onTap;
  final bool danger;

  @override
  State<_WinButton> createState() => _WinButtonState();
}

class _WinButtonState extends State<_WinButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final Color background;
    final Color iconColor;
    if (_hover && widget.danger) {
      background = QCopyColors.windowCloseHover;
      iconColor = Colors.white;
    } else if (_hover) {
      background = scheme.onSurface.withValues(alpha: .10);
      iconColor = scheme.onSurface;
    } else {
      background = Colors.transparent;
      iconColor = scheme.onSurfaceVariant;
    }
    return Material(
      color: background,
      child: Semantics(
        label: widget.tooltip,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: InkWell(
            onTap: widget.onTap,
            child: SizedBox(
              width: 46,
              height: 48,
              child: Center(
                child: LucideIcon(widget.icon, size: 13, color: iconColor),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
