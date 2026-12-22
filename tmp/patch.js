// Multi-line patch helper for CRLF files.
// Usage: node tmp/patch.js <file> <oldFile> <newFile>
// Replaces the first exact occurrence of oldFile's content (LF-normalized)
// with newFile's content, preserving the file's dominant line ending.
const fs = require('fs');
const [file, oldFile, newFile] = process.argv.slice(2);
let src = fs.readFileSync(file, 'utf8');
const crlf = src.includes('\r\n');
let oldText = fs.readFileSync(oldFile, 'utf8');
let newText = fs.readFileSync(newFile, 'utf8');
const norm = (s) => s.replace(/\r\n/g, '\n');
oldText = norm(oldText);
newText = norm(newText);
const normalized = norm(src);
const idx = normalized.indexOf(oldText);
if (idx === -1) {
  console.error('NOT FOUND: ' + oldText.slice(0, 120));
  process.exit(1);
}
if (normalized.indexOf(oldText, idx + 1) !== -1) {
  console.error('NOT UNIQUE');
  process.exit(1);
}
let out = normalized.slice(0, idx) + newText + normalized.slice(idx + oldText.length);
if (crlf) out = out.replace(/\n/g, '\r\n');
fs.writeFileSync(file, out);
console.log('patched ' + file);
