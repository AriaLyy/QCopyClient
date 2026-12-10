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
  'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'heic', 'heif', 'avif', 'svg',
  'tiff', 'tif', 'ico',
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

/// Sniffed image container format from raw magic bytes.
typedef ImageFormatSniff = ({String ext, String mime});

/// Inspects the leading magic bytes of [bytes] (only the first 16 bytes are
/// needed) and returns the canonical lowercase extension and MIME type when
/// they identify a known image format, or `null` otherwise.
ImageFormatSniff? sniffImageFormat(List<int>? bytes) {
  if (bytes == null || bytes.length < 2) return null;

  // PNG: 89 50 4E 47 0D 0A 1A 0A
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A) {
    return (ext: 'png', mime: 'image/png');
  }

  // JPEG: FF D8 FF
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return (ext: 'jpg', mime: 'image/jpeg');
  }

  // GIF87a / GIF89a
  if (bytes.length >= 6 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x38 &&
      (bytes[4] == 0x37 || bytes[4] == 0x39) &&
      bytes[5] == 0x61) {
    return (ext: 'gif', mime: 'image/gif');
  }

  // WebP: RIFF....WEBP
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return (ext: 'webp', mime: 'image/webp');
  }

  // ISO BMFF (HEIC / HEIF / AVIF): ....ftyp<brand>
  if (bytes.length >= 12 &&
      bytes[4] == 0x66 &&
      bytes[5] == 0x74 &&
      bytes[6] == 0x79 &&
      bytes[7] == 0x70) {
    final brand = String.fromCharCodes(bytes.sublist(8, 12));
    if (brand == 'heic' ||
        brand == 'heix' ||
        brand == 'hevc' ||
        brand == 'hevx' ||
        brand == 'mif1' ||
        brand == 'msf1') {
      return (ext: 'heic', mime: 'image/heic');
    }
    if (brand == 'avif' || brand == 'avis') {
      return (ext: 'avif', mime: 'image/avif');
    }
  }

  // TIFF: II*\0 (little-endian) or MM\0* (big-endian)
  if (bytes.length >= 4 &&
      ((bytes[0] == 0x49 &&
              bytes[1] == 0x49 &&
              bytes[2] == 0x2A &&
              bytes[3] == 0x00) ||
          (bytes[0] == 0x4D &&
              bytes[1] == 0x4D &&
              bytes[2] == 0x00 &&
              bytes[3] == 0x2A))) {
    return (ext: 'tiff', mime: 'image/tiff');
  }

  // ICO: 00 00 01 00
  if (bytes.length >= 4 &&
      bytes[0] == 0x00 &&
      bytes[1] == 0x00 &&
      bytes[2] == 0x01 &&
      bytes[3] == 0x00) {
    return (ext: 'ico', mime: 'image/x-icon');
  }

  // BMP: BM
  if (bytes[0] == 0x42 && bytes[1] == 0x4D) {
    return (ext: 'bmp', mime: 'image/bmp');
  }

  return null;
}

/// Canonical lowercase file extension (without dot) for a specific [mime],
/// or `null` when [mime] is empty, generic (`application/octet-stream`), or
/// unknown.
String? extensionForMime(String mime) {
  final normalized = mime.split(';').first.trim().toLowerCase();
  if (normalized.isEmpty || normalized == 'application/octet-stream') {
    return null;
  }
  return _kMimeToExtension[normalized];
}

const Map<String, String> _kMimeToExtension = {
  'image/png': 'png',
  'image/jpeg': 'jpg',
  'image/jpg': 'jpg',
  'image/gif': 'gif',
  'image/webp': 'webp',
  'image/bmp': 'bmp',
  'image/x-ms-bmp': 'bmp',
  'image/heic': 'heic',
  'image/heif': 'heic',
  'image/avif': 'avif',
  'image/svg+xml': 'svg',
  'image/tiff': 'tiff',
  'image/x-icon': 'ico',
  'image/vnd.microsoft.icon': 'ico',
  'application/pdf': 'pdf',
  'application/zip': 'zip',
  'application/x-zip-compressed': 'zip',
  'application/json': 'json',
  'text/plain': 'txt',
  'text/markdown': 'md',
  'text/csv': 'csv',
  'text/html': 'html',
  'video/mp4': 'mp4',
  'audio/mpeg': 'mp3',
};

/// Image MIME type for an image filename extension (case-insensitive), or
/// `null` when [filename] does not carry a known image extension.
String? imageMimeForFilename(String filename) =>
    _kImageExtToMime[fileExtensionOf(filename)];

const Map<String, String> _kImageExtToMime = {
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'bmp': 'image/bmp',
  'heic': 'image/heic',
  'heif': 'image/heic',
  'avif': 'image/avif',
  'svg': 'image/svg+xml',
  'tiff': 'image/tiff',
  'tif': 'image/tiff',
  'ico': 'image/x-icon',
};

/// Guarantees [filename] carries a usable file extension when the content is an
/// image or carries a specific [mime].
///
/// Priority when an extension must be synthesized:
/// 1. Magic bytes in [headerBytes] (ground truth — overrides wrong MIME tags).
/// 2. [extensionForMime] on [mime].
/// 3. `'png'` fallback when the item is definitely an image.
///
/// Already-valid extensions are preserved untouched; for image-shaped content a
/// trailing non-image dot segment (e.g. a date `Screenshot_2026.12.08`) is NOT
/// mistaken for an image extension.
String ensureFilenameExtension(
  String filename, {
  String mime = '',
  List<int>? headerBytes,
  bool isImage = false,
}) {
  final trimmed = filename.trim();
  final sniffed = sniffImageFormat(headerBytes);
  final imageLike = isImage ||
      sniffed != null ||
      mime.split(';').first.trim().toLowerCase().startsWith('image/');
  final ext = fileExtensionOf(trimmed);

  if (imageLike) {
    if (kImageExtensions.contains(ext)) return trimmed;
    final resolved = sniffed?.ext ?? extensionForMime(mime) ?? 'png';
    final base = trimmed.isEmpty ? 'image' : trimmed;
    return '$base.$resolved';
  }

  if (ext.isNotEmpty) return trimmed;
  final fromMime = extensionForMime(mime);
  if (fromMime == null) return trimmed;
  final base = trimmed.isEmpty ? 'file' : trimmed;
  return '$base.$fromMime';
}
