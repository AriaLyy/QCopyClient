const fs = require('fs');
const [,, title, head, bodyFile, out] = process.argv;
fs.writeFileSync(out, JSON.stringify({
  title, head, base: 'releases/20260805/2.0',
  body: fs.readFileSync(bodyFile, 'utf8'),
}));
console.log('written', out);
