// Generates lib/presentation/shared/icons/lucide_table.dart from the
// extracted design table (test/goldens/lucide_design_table.json). Run from
// docs/design/previews after re-extracting: node extract-lucide.cjs && node
// gen-lucide-dart.cjs
const fs = require('fs');
const golden = JSON.parse(fs.readFileSync(
  'D:/WeokSpace/QCopyClient-worktrees/feature-193/apps/qcopy_app/test/goldens/lucide_design_table.json',
  'utf8',
));
const lines = [];
lines.push("// GENERATED from docs/design/previews/qcopy-glass-pages.js `var I`");
lines.push("// (the design's Lucide table) via extract-lucide.cjs — do not hand-edit;");
lines.push("// regenerate instead. The design_contract_test guards byte parity.");
lines.push('const Map<String, String> kLucideSvg = {');
for (const [k, v] of Object.entries(golden)) {
  lines.push("  '$name': $value,".replace('$name', k).replace('$value', JSON.stringify(v)));
}
lines.push('};');
fs.writeFileSync(
  'D:/WeokSpace/QCopyClient-worktrees/feature-193/apps/qcopy_app/lib/presentation/shared/icons/lucide_table.dart',
  lines.join('\n') + '\n',
);
console.log('written', Object.keys(golden).length, 'icons');
