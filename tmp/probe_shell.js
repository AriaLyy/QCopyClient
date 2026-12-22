const fs = require('fs');
const p = 'apps/qcopy_app/lib/core/shell/shell_scaffold.dart';
let s = fs.readFileSync(p, 'utf8');
const mode = process.argv[2];
if (mode === 'out') {
  s = s.replace('    // PROBE_NO_OVERLAY\n', '');
  s = s.replace('    // PROBE_NO_TITLEBAR\n', '');
  fs.writeFileSync(p, s);
  console.log('probes out');
  process.exit(0);
}
// probe: skip Overlay in sheet shell
if (!s.includes('    return Overlay(')) { console.error('NO OVERLAY'); process.exit(1); }
s = s.replace('    return Overlay(', '    // PROBE_NO_OVERLAY\n    if (const bool.fromEnvironment(\'P1\')) return _sheetWithoutOverlay();\n    return Overlay(');
// probe: skip titlebar
if (!s.includes('                GlassTitleBar(')) { console.error('NO TITLEBAR'); process.exit(1); }
s = s.replace('                GlassTitleBar(', "                if (const bool.fromEnvironment('P2')) const SizedBox(height: 48) else\n                GlassTitleBar(");
fs.writeFileSync(p, s);
console.log('probes in');
