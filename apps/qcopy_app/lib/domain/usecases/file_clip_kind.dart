/// File-kind classification and size formatting shared by every surface that
/// renders a file clip (2026-10 file-list redesign).
///
/// The clip row's `payload` is the only carrier of file identity, and rows
/// recorded before the metadata fix carry a bare filename with no mime or
/// size — so a mime-only classifier silently degrades those rows to "other"
/// (empty type filters, grey generic icons). Extension fallback lives here so
/// the file list and the chat file cards agree on one taxonomy.
library;

/// Coarse file kinds used for icon colour coding and the type filters.
enum FileClipKind { document, image, archive, other }

/// Extensions treated as images (also the chat card's thumbnail set).
const Set<String> kImageExtensions = {
  'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'heic', 'heif', 'svg', 'tiff',
  'tif', 'ico',
};

/// Extensions treated as archives.
const Set<String> kArchiveExtensions = {
  'zip', 'rar', '7z', 'tar', 'gz', 'tgz', 'bz2', 'xz', 'iso', 'cab', 'apk',
  'ipa',
};

/// Extensions treated as documents (text, office, ebook, data).
const Set<String> kDocumentExtensions = {
  'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'txt', 'md', 'rtf',
  'csv', 'odt', 'ods', 'odp', 'pages', 'numbers', 'key', 'epub', 'mobi',
  'log', 'json', 'yaml', 'yml', 'xml',
};

/// Lowercase extension of [filename] without the dot ('' when it has none).
String fileExtensionOf(String filename) {
  final slash = filename.lastIndexOf(RegExp(r'[\\/]'));
  final base = slash < 0 ? filename : filename.substring(slash + 1);
  final dot = base.lastIndexOf('.');
  if (dot <= 0 || dot == base.length - 1) return '';
  return base.substring(dot + 1).toLowerCase();
}

/// Kind from a MIME string alone ('' / generic octet-stream ⇒ other).
FileClipKind fileClipKindFromMime(String mime) {
  final lower = mime.toLowerCase();
  if (lower.isEmpty || lower == 'application/octet-stream') {
    return FileClipKind.other;
  }
  if (lower.startsWith('image/')) return FileClipKind.image;
  if (lower.startsWith('text/') ||
      lower == 'application/pdf' ||
      lower == 'application/msword' ||
      lower.startsWith('application/vnd.') ||
      lower.startsWith('application/x-abiword') ||
      lower == 'application/rtf') {
    return FileClipKind.document;
  }
  if (lower == 'application/zip' ||
      lower == 'application/x-zip-compressed' ||
      lower == 'application/x-rar-compressed' ||
      lower == 'application/x-7z-compressed' ||
      lower == 'application/x-tar' ||
      lower == 'application/gzip') {
    return FileClipKind.archive;
  }
  return FileClipKind.other;
}

/// Kind from the filename extension alone.
FileClipKind fileClipKindFromName(String filename) {
  final ext = fileExtensionOf(filename);
  if (kImageExtensions.contains(ext)) return FileClipKind.image;
  if (kArchiveExtensions.contains(ext)) return FileClipKind.archive;
  if (kDocumentExtensions.contains(ext)) return FileClipKind.document;
  return FileClipKind.other;
}

/// Kind of a file clip: mime wins, but an unclassified mime falls back to the
/// extension (a bare-name legacy row and an octet-stream mime both say
/// nothing about the actual type).
FileClipKind classifyFileClip({required String filename, String mime = ''}) {
  final byMime = fileClipKindFromMime(mime);
  if (byMime != FileClipKind.other) return byMime;
  return fileClipKindFromName(filename);
}

/// Humanized byte size ("1.5 MB"); null when the size is unknown or zero.
///
/// Units are IEC-labelled over raw counts because the list shows them as a
/// scannable column next to the filename.
String? formatFileClipSize(int? bytes) {
  if (bytes == null || bytes <= 0) return null;
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}
