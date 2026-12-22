const fs = require('fs');
const p = 'apps/qcopy_app/lib/core/shell/shell_scaffold.dart';
let s = fs.readFileSync(p, 'utf8');
const probe = "    if (const bool.fromEnvironment('SKIP_AURORA_PROBE')) {\n      return const SizedBox.expand();\n    }\n";
if (process.argv[2] === 'out') {
  if (!s.includes(probe)) { console.log('probe absent'); process.exit(0); }
  s = s.replace(probe, '');
  fs.writeFileSync(p, s);
  console.log('probe out');
} else {
  if (s.includes(probe)) { console.log('probe already in'); process.exit(0); }
  const anchor = '    return AuroraBackground(\n      key: const Key(\'glass_aurora\'),';
  if (!s.includes(anchor)) { console.error('ANCHOR NOT FOUND'); process.exit(1); }
  s = s.replace(anchor, probe + anchor);
  fs.writeFileSync(p, s);
  console.log('probe in');
}
