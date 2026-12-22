const fs = require('fs');
const p = 'apps/qcopy_app/lib/data/glass/glass_providers.dart';
let s = fs.readFileSync(p, 'utf8');
if (process.argv[2] === 'out') {
  s = s.replace('    if (kIsTest) return GlassPreset.auroraDawn; // PROBE\n', '');
  fs.writeFileSync(p, s);
  console.log('probe out');
} else {
  const anchor = '    final repository = ref.read(glassPrefsRepositoryProvider);';
  if (!s.includes(anchor)) { console.error('NOT FOUND'); process.exit(1); }
  s = s.replace(anchor, "    if (kIsTest) return GlassPreset.auroraDawn; // PROBE\n" + anchor);
  if (!s.includes("import 'package:flutter/foundation.dart'")) {
    s = s.replace("import 'package:flutter_riverpod/flutter_riverpod.dart';",
      "import 'package:flutter/foundation.dart' show kIsTest;\nimport 'package:flutter_riverpod/flutter_riverpod.dart';");
  }
  fs.writeFileSync(p, s);
  console.log('probe in');
}
