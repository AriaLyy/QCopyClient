/// Aurora background preset model (液态玻璃 B, FR-2).
///
/// The four presets mirror `core.js core.palettes`; the colour values live
/// in the token file ([QCopyAuroraPalettes]) — this enum is the persisted
/// identity only (preference key `qcopy.glass.backgroundPreset:string`,
/// zero-migration: the key is new, no existing key changes shape).
library;

import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart'
    show AuroraPalette, QCopyAuroraPalettes;

/// One of the four aurora backgrounds — plus the plain solid fill.
enum GlassPreset {
  /// 晨光 — the default (preview pal=0).
  auroraDawn,

  /// 苔原.
  tundra,

  /// 暮色.
  dusk,

  /// 墨色.
  ink,

  /// 纯色 (2026-12-17 用户追加): no aurora at all — a plain base fill.
  solid,
}

/// Naming / palette helpers on [GlassPreset].
extension GlassPresetX on GlassPreset {
  /// Persisted enum name (`qcopy.glass.backgroundPreset` value).
  String get storedName => switch (this) {
        GlassPreset.auroraDawn => 'aurora-dawn',
        GlassPreset.tundra => 'tundra',
        GlassPreset.dusk => 'dusk',
        GlassPreset.ink => 'ink',
        GlassPreset.solid => 'solid',
      };

  /// Palette (base + blobs) for this preset. The `solid` preset never
  /// reaches this (the painter draws a plain fill) — it falls through to
  /// the clamped palette lookup.
  AuroraPalette palette() {
    final index = GlassPreset.values.indexOf(this);
    return QCopyAuroraPalettes.byIndex(index);
  }

  /// Parses a stored name; unknown / corrupt values fall back to the
  /// default (晨光) per the error-handling strategy (05 §4).
  static GlassPreset fromStoredName(String? name) =>
      switch (name) {
        'tundra' => GlassPreset.tundra,
        'dusk' => GlassPreset.dusk,
        'ink' => GlassPreset.ink,
        'solid' => GlassPreset.solid,
        _ => GlassPreset.solid,
      };
}
