/// The desktop narrow-window breakpoint (04-UI设计 §2: 桌面 <900px 紧凑壳).
///
/// A named domain constant so shell code reads intent; the number itself
/// lives in the token file ([QCopyGlassDimens.narrowBreakpoint]) per the
/// token iron rule.
library;

import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart'
    show QCopyGlassDimens;

/// Narrow compact shell threshold (preview 760 档).
const double kGlassNarrowBreakpoint = QCopyGlassDimens.narrowBreakpoint;
