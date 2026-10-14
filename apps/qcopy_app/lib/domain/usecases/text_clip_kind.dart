/// Kind classification for TEXT clips (history popup / chat list, 2026-10
/// redesign): the row used to show one identical grey glyph for every text
/// entry, so a URL, a file path and a log line were visually the same thing.
///
/// Deliberately coarse and cheap — the payload's first line is already in
/// memory, so this is a few prefix tests, never a parse.
library;

/// Text-clip kinds worth distinguishing by glyph.
enum TextClipKind { url, path, code, plain }

/// Kind of a text payload (only the first line is inspected).
TextClipKind classifyTextClip(String payload) {
  final line = _firstLine(payload);
  if (line.isEmpty) return TextClipKind.plain;
  final lower = line.toLowerCase();
  if (lower.startsWith('http://') ||
      lower.startsWith('https://') ||
      lower.startsWith('ftp://') ||
      lower.startsWith('www.')) {
    return TextClipKind.url;
  }
  // Windows drive path ("D:\x") or a POSIX/UNC path — the clipboard on this
  // machine is full of them.
  if (RegExp(r'^[a-z]:[\\/]').hasMatch(lower) ||
      lower.startsWith(r'\\') ||
      line.startsWith('/')) {
    return TextClipKind.path;
  }
  // Code-ish: a bracket/brace ending, a shebang, or an obvious declaration.
  if (line.startsWith('#!') ||
      RegExp(r'[;{}]\s*$').hasMatch(line) ||
      RegExp(r'^(import |function |def |class |pub |fn |let |const )')
          .hasMatch(line)) {
    return TextClipKind.code;
  }
  return TextClipKind.plain;
}

String _firstLine(String payload) {
  final break_ = payload.indexOf(RegExp(r'[\r\n]'));
  return (break_ < 0 ? payload : payload.substring(0, break_)).trim();
}
