/// One user-configurable shortcut: the live accelerator, what may be applied,
/// and how (设置 → 快捷键).
///
/// Both rows of the 快捷键 group record through this contract, so one
/// recorder dialog serves every shortcut — the popup hotkey (global, OS
/// registration) and the in-app search shortcut alike.
library;

import 'package:flutter/foundation.dart' show ValueListenable;

abstract class ShortcutSetting {
  /// The accelerator in force RIGHT NOW (canonical form). The caps on the
  /// row and every keycap chip in the app read the same notifier.
  ValueListenable<String> get value;

  /// Canonicalizes [raw], or null when it may not be applied to THIS
  /// shortcut (outside the vocabulary, or reserved by another one).
  String? canonicalize(String raw);

  /// Puts [canonical] (a value [canonicalize] returned) in force: persisted
  /// and published. A global shortcut throws when the OS refused it — the
  /// previous accelerator then stays in force.
  Future<void> apply(String canonical);

  /// Back to the platform default (persisted override cleared).
  Future<void> reset();
}
