# Vendored tray_manager (QCopy fork of 0.5.3)

Source: pub.dev tray_manager 0.5.3 (sha256 1a659b08...), vendored as a path
dependency. Upstream 0.5.3 builds the tray context menu as a plain native
menu (AppendMenuW / NSMenuItem title), which cannot color a menu item's
text or glyph — QCopy's tray status row ("● Connected") rendered entirely
in the system disabled-grey (MF_GRAYED / greyed NSMenuItem).

## The patch (upstream-safe, additive)

Both patches read the optional `icon` string that menu_base's
`MenuItem.toJson` already serializes (upstream ignores it). QCopy passes
`#RRGGBB` there to request a colored status dot.

- **windows/tray_manager_plugin.cpp** — parses `#RRGGBB`, renders an
  anti-aliased premultiplied-ARGB circle DIB attached with `MIIM_BITMAP`
  (drawn left of the text, no owner-draw). Format trap, established
  empirically by the %TEMP% probe (probe2, 2026-12-06): the tray menu
  honors per-pixel alpha ONLY with a plain BITMAPINFOHEADER + BI_RGB
  32bpp DIB, premultiplied; the BITMAPV5HEADER + BI_BITFIELDS alpha-mask
  variant paints the transparent corners BLACK, and straight (non-
  premultiplied) alpha turns the anti-aliased circle into a square.
  Bitmaps are cached per color and freed on WM_DESTROY. Caller must pass
  the row as NOT disabled (MF_GRAYED would grey the whole row) and must
  strip the "●" glyph from the label (the bitmap replaces it).
- **macos/.../TrayMenu.swift** — renders `attributedTitle` with the "●"
  run tinted and the rest `labelColor`; plain title otherwise.

Verified on Windows by an isolated probe (%TEMP% qcopy_tray_probe, 2026-12-06):
MIIM_BITMAP + MF_STRING draw both bitmap and text; probe2 dumped the menu
pixels and graded four alpha formats — only BITMAPINFOHEADER/BI_RGB/
premultiplied renders a clean circle (probe2_out.png); it also checks the
dot's corner pixels for black boxes, which the first probe (presence-only)
missed.

Keep patch additions ASCII-only (MSVC C4819 trap). When bumping upstream,
re-apply on top of the new source; both patches are small and localized.
