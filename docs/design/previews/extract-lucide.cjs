// Extract the design Lucide icon table (const I = {...} in qcopy-glass-pages.js)
// into a golden JSON consumed by the Lucide widget structure test (T-9, AC-T9-2).
const fs = require('fs');
const src = fs.readFileSync(
  'D:/WeokSpace/QCopyClient/docs/design/previews/qcopy-glass-pages.js',
  'utf8',
);
const m = src.match(/var I = \{([\s\S]*?)\n  \};/);
if (!m) throw new Error('icon table not found');
const body = m[1];
const entries = [...body.matchAll(/(\w+):\s*'((?:[^'\\]|\\.)*)'/g)].map((x) => [
  x[1],
  x[2],
]);
const out = {};
for (const [k, v] of entries) out[k] = v;
const dest =
  'D:/WeokSpace/QCopyClient-worktrees/feature-193/apps/qcopy_app/test/goldens/lucide_design_table.json';
fs.writeFileSync(dest, JSON.stringify(out, null, 1));
console.log('icons:', Object.keys(out).length);
console.log(Object.keys(out).join(','));
