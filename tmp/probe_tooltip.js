const fs = require('fs');
const p = 'apps/qcopy_app/lib/core/shell/shell_nav_rail.dart';
let s = fs.readFileSync(p, 'utf8');
const mode = process.argv[2];
if (mode === 'out') {
  s = s.replace('// PROBE_NO_TOOLTIP\n', '');
  s = s.replace('            ? (/* PROBE_NO_TOOLTIP */ false\n                ? _navBody(context, scheme, content)\n                : Tooltip(message: label, child: _navBody(context, scheme, content)))', '            ? _navBody(context, scheme, content)');
  fs.writeFileSync(p, s);
  console.log('probe out');
  process.exit(0);
}
const anchor = '            ? Tooltip(message: label, child: _navBody(context, scheme, content))';
if (!s.includes(anchor)) { console.error('NOT FOUND'); process.exit(1); }
s = s.replace(anchor, '            ? (/* PROBE_NO_TOOLTIP */ false\n                ? _navBody(context, scheme, content)\n                : Tooltip(message: label, child: _navBody(context, scheme, content)))');
fs.writeFileSync(p, s);
console.log('probe in');
