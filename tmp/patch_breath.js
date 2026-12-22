const fs = require('fs');
const p = 'apps/qcopy_app/lib/presentation/shared/glass/aurora_background.dart';
let s = fs.readFileSync(p, 'utf8');
const j = (a) => a.join('\n');
let old1 = j([
  '/// Whether the aurora breathing loop runs. Tests park it (an always-',
  '/// repeating ticker breaks pumpAndSettle across the whole suite);',
  '/// production keeps the AA-4 breathing alive.',
  'bool auroraBreathingEnabled =',
  "    !Platform.environment.containsKey('FLUTTER_TEST');",
]);
let new1 = j([
  '/// Whether the aurora breathing loop runs. Tests park it (an always-',
  '/// repeating ticker breaks pumpAndSettle across the whole suite);',
  '/// production keeps the AA-4 breathing alive. Detected without importing',
  '/// flutter_test: the automated binding announces itself by type name',
  '/// (this Flutter fork does not export FLUTTER_TEST into the environment).',
  'bool get auroraBreathingEnabled {',
  '  if (Platform.environment.containsKey(\'FLUTTER_TEST\')) return false;',
  '  final binding = WidgetsBinding.instance;',
  '  return !binding.runtimeType.toString().contains(\'TestWidgetsFlutterBinding\');',
  '}',
]);
if (!s.includes(old1)) { console.error('NOT FOUND 1'); process.exit(1); }
s = s.replace(old1, new1);
fs.writeFileSync(p, s);
console.log('patched');
