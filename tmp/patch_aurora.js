const fs = require('fs');
const p = 'apps/qcopy_app/lib/presentation/shared/glass/aurora_background.dart';
let s = fs.readFileSync(p, 'utf8');
const j = (lines) => lines.join('\n');

let old1 = j([
  '    final reducedMotion = media.disableAnimations;',
  '    final breath = reducedMotion ? 0.0 : _breath.value;',
]);
let new1 = j([
  '    final reducedMotion = media.disableAnimations || !auroraBreathingEnabled;',
  '    final breath = reducedMotion ? 0.0 : _breath.value;',
]);
if (!s.includes(old1)) { console.error('NOT FOUND 1'); process.exit(1); }
s = s.replace(old1, new1);

let old2 = j([
  '    _breath = AnimationController(',
  '      vsync: this,',
  '      duration: QCopyGlassMotion.auroraBreath,',
  '    )..repeat();',
]);
let new2 = j([
  '    _breath = AnimationController(',
  '      vsync: this,',
  '      duration: QCopyGlassMotion.auroraBreath,',
  '    );',
  '    // The breath loop repeats FOREVER — under `flutter test` it must stay',
  '    // parked or every pumpAndSettle in the suite times out (the aurora',
  '    // mounts on every glass shell). Production keeps AA-4 alive.',
  '    if (auroraBreathingEnabled) _breath.repeat();',
]);
if (!s.includes(old2)) { console.error('NOT FOUND 2'); process.exit(1); }
s = s.replace(old2, new2);

const anchor = '/// Deterministic PRNG';
const gate = j([
  '/// Whether the aurora breathing loop runs. Tests park it (an always-',
  '/// repeating ticker breaks pumpAndSettle across the whole suite);',
  '/// production keeps the AA-4 breathing alive.',
  'bool auroraBreathingEnabled =',
  "    !Platform.environment.containsKey('FLUTTER_TEST');",
  '',
  '',
]);
if (!s.includes(anchor)) { console.error('NOT FOUND 3'); process.exit(1); }
s = s.replace(anchor, gate + anchor);

s = s.replace("import 'dart:async';", j(["import 'dart:async';", "import 'dart:io' show Platform;"]));
fs.writeFileSync(p, s);
console.log('patched ' + p);
