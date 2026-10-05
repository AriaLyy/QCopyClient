// T-32 (UI design §5.2 step-m1 / §5.7): the 240x240 corner-bracket scan frame
// with the 2s looping scan line (reduced-motion fallback: static brackets).
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// The QR scan reticle: four corner brackets and a top-to-bottom scan line.
class ScanFrame extends StatefulWidget {
  /// Constructs the frame.
  const ScanFrame({
    super.key,
    this.size = 240,
    this.invalid = false,
  });

  /// Frame edge length in logical pixels (240dp per UI §5.2).
  final double size;

  /// Raised briefly when a scanned code was not a QCopy payload — the
  /// brackets flash danger (UI §5.5).
  final bool invalid;

  @override
  State<ScanFrame> createState() => _ScanFrameState();
}

class _ScanFrameState extends State<ScanFrame>
    with SingleTickerProviderStateMixin {
  late final AnimationController _line = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  );

  bool _lineStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_lineStarted) return;
    _lineStarted = true;
    // Reduced-motion fallback (UI §5.7): static brackets, no scan line.
    if (!MediaQuery.disableAnimationsOf(context)) {
      _line.repeat();
    }
  }

  @override
  void dispose() {
    _line.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = widget.invalid
        ? (theme.brightness == Brightness.dark
            ? QCopyColors.statusOfflineDark
            : QCopyColors.statusOfflineLight)
        : Colors.white;

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _line,
        builder: (context, _) => Stack(
          clipBehavior: Clip.none,
          children: [
            // Four corner brackets (28dp arms, 3dp stroke).
            _bracket(alignment: Alignment.topLeft, color: color),
            _bracket(alignment: Alignment.topRight, color: color),
            _bracket(alignment: Alignment.bottomLeft, color: color),
            _bracket(alignment: Alignment.bottomRight, color: color),
            // Scan line sweeping top → bottom with a fade.
            if (_line.isAnimating)
              Positioned(
                left: 16,
                right: 16,
                top: 16 + (_line.value * (widget.size - 32)),
                child: Opacity(
                  opacity: 0.9 - (0.6 * (_line.value - 0.5).abs() * 2),
                  child: Container(
                    height: 2,
                    color: color,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _bracket({required Alignment alignment, required Color color}) {
    const arm = 28.0;
    const stroke = 3.0;
    return Align(
      alignment: alignment,
      child: Container(
        width: arm,
        height: arm,
        decoration: BoxDecoration(
          border: Border(
            left: alignment.x < 0
                ? BorderSide(color: color, width: stroke)
                : BorderSide.none,
            right: alignment.x > 0
                ? BorderSide(color: color, width: stroke)
                : BorderSide.none,
            top: alignment.y < 0
                ? BorderSide(color: color, width: stroke)
                : BorderSide.none,
            bottom: alignment.y > 0
                ? BorderSide(color: color, width: stroke)
                : BorderSide.none,
          ),
        ),
      ),
    );
  }
}
