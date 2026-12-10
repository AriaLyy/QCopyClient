/// The metadata a landed file clip carries in [RecentItem.payload], plus the
/// single encoder/decoder pair every writer and reader shares (2026-10
/// file-list redesign).
///
/// This lives in the domain because the receive paths (broadcast handler,
/// mobile broadcast service), the own-send mirror (clipboard watcher), the
/// replay decode (assistant providers) and the file list all read and write
/// the same shape — the earlier split (each landing path storing a bare
/// filename, the list expecting JSON) is what made every row render as
/// "file" with no size and disabled the type filters.
library;

import 'dart:convert';
import 'dart:io';

import 'package:qcopy_app/domain/usecases/file_clip_kind.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

export 'package:qcopy_app/domain/usecases/file_clip_kind.dart';

/// The one-line text a landed clip contributes to the UI (bubble caption,
/// history row, search haystack, save-as filename).
///
/// File clips resolve through [FileMetadata.fromItem] so a JSON payload never
/// leaks braces into the chat; text and image clips carry plain display
/// strings and pass through untouched.
String clipDisplayLabel(RecentItem item) {
  if (item.type != ClipItemType.fileSmall &&
      item.type != ClipItemType.fileLarge) {
    return item.payload ?? '';
  }
  return FileMetadata.fromItem(item).filename;
}

/// 聊天气泡的文本上限 (2026-11-28 用户报告: 复制几千行长文本聊天页卡死).
///
/// 上限有两把尺: 行数是视觉上限 ([kClipBubbleMaxLines]), 字符数是排版预算
/// —— Flutter 的 Text 即使设了 maxLines 也要对整串做断行布局, 40 万字符
/// 每帧都卡. 超限条目的全文走滚动查看器 ([showClipTextViewer]), 不进转写.
const int kClipBubbleMaxLines = 20;
const int kClipBubbleMaxChars = 1200;

/// Bubbles' display text: file clips resolve the filename; TEXT clips are
/// capped to the bubble budget above. The full payload never rides the
/// transcript — the tap opens the viewer with [RecentItem.payload] intact.
String capBubbleText(String text) {
  final lines = text.split('\n');
  final overLines = lines.length > kClipBubbleMaxLines;
  var capped = overLines
      ? lines.take(kClipBubbleMaxLines).join('\n')
      : text;
  final overChars = capped.length > kClipBubbleMaxChars;
  if (overChars) {
    capped = capped.substring(0, kClipBubbleMaxChars);
  }
  if (overLines || overChars) {
    capped = '$capped…';
  }
  return capped;
}

/// Whether the payload needs the 全文 viewer (anything the bubble caps cut).
bool clipTextExceedsBubbleCap(String payload) {
  if (payload.length > kClipBubbleMaxChars) return true;
  var newlines = 0;
  for (var i = 0; i < payload.length; i++) {
    if (payload.codeUnitAt(i) == 0x0A) {
      newlines++;
      if (newlines >= kClipBubbleMaxLines) return true;
    }
  }
  return false;
}

/// Chat bubble label: capped display text for TEXT clips, the file / other
/// label otherwise. The a11y phrase rides the same cap — a 400k-char
/// Semantics label is its own freeze source.
String clipBubbleDisplayLabel(RecentItem item) {
  if (item.type == ClipItemType.text) {
    return capBubbleText(item.payload ?? '');
  }
  return clipDisplayLabel(item);
}

/// The renderable preview bytes of a landed clip, when one rode inline.
///
/// Wire `thumbnail_b64` for image clips, and for image-shaped file clips the
/// inline bytes (`data_b64`) or the hub record's base64 `payload` slot. Both
/// receive paths (mobile service, desktop handler) decode through here — the
/// drift between two copies of this rule is what made received pictures render
/// as file rows. A malformed base64 from a peer degrades to no preview, never
/// to a failed clip.
List<int>? imagePreviewOfClip(BroadcastClipPayload payload) {
  final String? encoded;
  switch (payload.type) {
    case ClipType.image:
      encoded = payload.body.thumbnailB64;
    case ClipType.fileSmall:
    case ClipType.fileLarge:
      final mime = payload.body.mime ?? '';
      encoded = mime.startsWith('image/')
          ? payload.body.dataB64 ?? payload.body.thumbnailB64
          : null;
    case ClipType.text:
      encoded = null;
  }
  if (encoded == null || encoded.isEmpty) return null;
  try {
    return base64Decode(encoded);
  } on FormatException {
    return null;
  }
}

/// Whether one record's content is a picture the surfaces can render inline.
///
/// Mime first, filename extension as the fallback ([FileClipKind]) — a peer
/// that sends no mime still gets a picture, not a file box. The receive
/// pipeline (auto-fetch the content) and the chat bubble (hydrate the preview)
/// both ask this one question, so they cannot drift apart.
bool isImageShapedClip(RecentItem item) => switch (item.type) {
      ClipItemType.image => true,
      ClipItemType.fileSmall || ClipItemType.fileLarge =>
        FileMetadata.fromItem(item).kind == FileClipKind.image,
      ClipItemType.text => false,
    };

/// Synchronously reads up to [maxBytes] leading bytes from [path] for magic
/// header sniffing, returning `null` if the file does not exist or cannot be
/// read. Synchronous on purpose: 32-byte local reads complete immediately and
/// never suspend inside FakeAsync widget tests.
List<int>? readFileHeaderBytesSync(String path, {int maxBytes = 32}) {
  try {
    final file = File(path);
    if (!file.existsSync()) return null;
    final raf = file.openSync();
    try {
      return raf.readSync(maxBytes);
    } finally {
      raf.closeSync();
    }
  } on Object {
    return null;
  }
}

/// Export filename for handing [item] to the OS (share sheet, default viewer,
/// save-as dialog).
///
/// Resolves the clip's display name (falling back to `dedupHash`) and ensures a
/// real file extension when the clip is an image or carries a known MIME —
/// clipboard images (`clipboard-image`), shared images (`shared-image`), and
/// `ClipItemType.image` rows (bare storage-key hash) otherwise reach Android's
/// `share_plus` / WeChat without an extension and cannot be opened.
///
/// When [sourcePath] is provided and [headerBytes] is omitted, leading bytes
/// are sniffed from disk ONLY if the candidate name still needs an extension.
String clipExportFilename(
  RecentItem item, {
  List<int>? headerBytes,
  String? sourcePath,
}) {
  final label = clipDisplayLabel(item).trim();
  final base = label.isEmpty ? item.dedupHash : label;
  final meta = (item.type == ClipItemType.fileSmall ||
          item.type == ClipItemType.fileLarge)
      ? FileMetadata.fromItem(item)
      : null;
  final mime = meta?.mime ?? '';
  final isImage = isImageShapedClip(item);

  var header = headerBytes;
  if (header == null && sourcePath != null) {
    final ext = fileExtensionOf(base);
    final needsSniff = isImage
        ? !kImageExtensions.contains(ext)
        : ext.isEmpty;
    if (needsSniff) {
      header = readFileHeaderBytesSync(sourcePath);
    }
  }

  return ensureFilenameExtension(
    base,
    mime: mime,
    headerBytes: header,
    isImage: isImage,
  );
}

/// Structured file metadata stored in [RecentItem.payload].
///
/// [RecentItem] has one nullable string column, so file metadata is
/// JSON-encoded there to surface filename, mime, size and the
/// content-addressed `storage_key` without extending the qcopy_sync model.
/// [encodeClipPayload] is the ONLY writer of that shape — receive, replay and
/// own-send mirror all go through it, so a row looks identical live and after
/// a resync.
///
/// Rows recorded before that encoding carry a bare filename (as may rows from
/// a peer that sends no mime/size): [fromItem] is the tolerant reader both
/// surfaces use, while [decodePayload] stays strict for callers that must
/// only act on real metadata.
class FileMetadata {
  /// Creates file metadata.
  const FileMetadata({
    required this.filename,
    required this.mime,
    required this.size,
    this.storageKey,
  });

  /// Original filename from the clip body (contract §2.4).
  final String filename;

  /// MIME type (e.g. `application/pdf`); '' when the row never carried one.
  final String mime;

  /// Raw byte count, 0 when unknown.
  final int size;

  /// Content-addressed storage key (sha256 hex). Null for file_small items
  /// whose bytes are inlined.
  final String? storageKey;

  /// Serializes to a JSON map.
  Map<String, dynamic> toJson() => {
        'filename': filename,
        'mime': mime,
        'size': size,
        if (storageKey != null) 'storage_key': storageKey,
      };

  /// Deserializes from a JSON map.
  factory FileMetadata.fromJson(Map<String, dynamic> json) {
    return FileMetadata(
      filename: json['filename'] as String? ?? 'unknown',
      mime: json['mime'] as String? ?? 'application/octet-stream',
      size: (json['size'] as num?)?.toInt() ?? 0,
      storageKey: json['storage_key'] as String?,
    );
  }

  /// Encodes to a JSON string for storage in [RecentItem.payload].
  String encodePayload() => jsonEncode(toJson());

  /// Decodes from a JSON string (the [RecentItem.payload] value).
  ///
  /// Returns null if [payload] is null, not valid JSON, or does not contain
  /// the expected `filename` field — i.e. for the legacy rows whose payload
  /// is a plain filename or storage key.
  static FileMetadata? decodePayload(String? payload) {
    if (payload == null || payload.isEmpty) return null;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is! Map<String, dynamic>) return null;
      if (!decoded.containsKey('filename')) return null;
      return FileMetadata.fromJson(decoded);
    } on FormatException {
      return null;
    }
  }

  /// The [RecentItem] payload a landed clip of [type]/[body] should carry.
  ///
  /// File clips serialize their full metadata (the list needs mime and size);
  /// text and image clips keep the plain display string, since the chat
  /// renders those payloads verbatim.
  static String encodeClipPayload(ClipType type, ClipBody body) {
    if (type != ClipType.fileSmall && type != ClipType.fileLarge) {
      return body.text ?? body.filename ?? body.fullStorageKey ?? '';
    }
    final filename =
        body.filename ?? body.fullStorageKey ?? body.text ?? 'file';
    return FileMetadata(
      filename: filename,
      mime: body.mime ?? 'application/octet-stream',
      size: body.size ?? 0,
      storageKey: body.storageKey ?? body.fullStorageKey,
    ).encodePayload();
  }

  /// Metadata of a landed [item] — never null, never a lie about the size.
  ///
  /// Falls back to treating the payload as a bare filename when the row
  /// predates [encodeClipPayload]: the kind then comes from the extension and
  /// the size stays unknown, which readers render as no size at all.
  static FileMetadata fromItem(RecentItem item) {
    final decoded = decodePayload(item.payload);
    if (decoded != null) return decoded;
    final raw = (item.payload ?? '').trim();
    final isKey = _isStorageKey(raw);
    return FileMetadata(
      filename: switch (raw) {
        '' => 'file',
        // JSON that failed to decode is not a filename — braces in a list row
        // would be worse than the generic label.
        _ when raw.startsWith('{') || raw.startsWith('[') => 'file',
        _ => raw.split(RegExp(r'[\\/]')).last,
      },
      mime: '',
      size: 0,
      storageKey: isKey ? raw : null,
    );
  }

  /// A bare sha256 hex digest (the storage-key-only payloads).
  static bool _isStorageKey(String raw) =>
      raw.length == 64 && RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(raw);

  /// Humanized byte size ("1.5 MB"), null when unknown.
  String? get sizeLabel => formatFileClipSize(size);

  /// Coarse kind of this file (mime first, extension fallback).
  FileClipKind get kind => classifyFileClip(filename: filename, mime: mime);

  /// The extension shown inside the file-list icon block, uppercase and at
  /// most 4 chars ('' when the name carries none).
  String get extensionBadge {
    final ext = fileExtensionOf(filename).toUpperCase();
    if (ext.length <= 4) return ext;
    return ext.substring(0, 4);
  }
}
