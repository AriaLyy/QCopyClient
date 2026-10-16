/// `file_picker` adapter for the chat composer's send entries (T-33,
/// US-T05 AC4; 发送文件 / 发送图片 since the 2026-10 chat redesign).
///
/// The only place the app touches the plugin. Selection results are mapped
/// to the domain [PickedFile] values through an injectable [OpenFiles] seam,
/// so the adapter runs on the host VM in tests without a platform channel
/// (same LSP contract as the mDNS and keystore adapters).
///
/// Paths (not bytes) are handed to the file send pipeline:
/// `ClipSendService.sendFile` streams the file from disk for the sha256 /
/// 512KB shunt, so `withData` stays off for [pickMultiple] and large picks
/// never land in the Dart heap. The image-only [pickImages] inverts that:
/// it loads bytes (`withData: true`) because image sends go through
/// `ClipSendService.sendImageBytes`, which takes raw content.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';

/// One raw selection result, plugin-free so tests can fabricate it.
class FilePickerEntry {
  const FilePickerEntry({
    required this.name,
    this.path,
    this.size,
    this.bytes,
  });

  /// Display name including extension.
  final String name;

  /// Absolute local path — null when the platform handed back a URI without
  /// a readable file path (that entry is dropped, see [FilePickerImpl]).
  final String? path;

  /// Size in bytes as reported by the picker.
  final int? size;

  /// Raw content when the pick loads data (image-only picks), else null.
  final List<int>? bytes;
}

/// Opens the system picker; null means the user cancelled.
typedef OpenFiles = Future<List<FilePickerEntry>?> Function();

Future<List<FilePickerEntry>?> _openPlatformFiles() async {
  final result = await FilePicker.platform.pickFiles(
    type: FileType.any,
    allowMultiple: true,
    withData: false,
  );
  if (result == null) return null;
  return [
    for (final file in result.files)
      FilePickerEntry(name: file.name, path: file.path, size: file.size),
  ];
}

Future<List<FilePickerEntry>?> _openPlatformImages() async {
  final result = await FilePicker.platform.pickFiles(
    type: FileType.image,
    allowMultiple: true,
    withData: true,
  );
  if (result == null) return null;
  return [
    for (final file in result.files)
      FilePickerEntry(
        name: file.name,
        path: file.path,
        size: file.size,
        bytes: file.bytes,
      ),
  ];
}

/// Opens the system save dialog for [fileName] and writes [sourcePath]'s
/// content to the chosen location; null means the user cancelled.
typedef SaveFileAs = Future<String?> Function(
    {required String fileName, required String sourcePath});

/// Verifies a copied file reached [expectedBytes] intact.
///
/// A truncated copy (disk full, interrupted SAF write) is DELETED and
/// reported — a "已保存" toast must never follow an incomplete file. The
/// cache copy stays intact, so the user can retry into another location.
Future<void> verifyCopiedBytes(String destPath, int expectedBytes) async {
  final dest = File(destPath);
  final written = await dest.length();
  if (written != expectedBytes) {
    try {
      await dest.delete();
    } on FileSystemException {
      // Best effort: an undeletable stub still fails the save below.
    }
    throw FileSystemException(
        'saved copy incomplete: expected $expectedBytes bytes, wrote $written',
        destPath);
  }
}

/// Copies [sourcePath] to [destPath] and verifies the byte count landed.
Future<void> copyAndVerify(String sourcePath, String destPath) async {
  final expected = await File(sourcePath).length();
  await File(sourcePath).copy(destPath);
  await verifyCopiedBytes(destPath, expected);
}

Future<String?> _openPlatformSaveAs({
  required String fileName,
  required String sourcePath,
}) async {
  if (Platform.isAndroid || Platform.isIOS) {
    // The plugin's mobile save writes the bytes itself (SAF create-document
    // flow) — the whole blob crosses the channel in one shot.
    final bytes = await File(sourcePath).readAsBytes();
    final saved = await FilePicker.platform.saveFile(
      fileName: fileName,
      bytes: bytes,
    );
    // Best effort: a real path can be length-checked; a content:// URI
    // cannot be stat'd from Dart, so the plugin's success return is trusted
    // there (the cache copy remains the verified source of truth).
    if (saved != null && !saved.startsWith('content://')) {
      await verifyCopiedBytes(saved, bytes.length);
    }
    return saved;
  }
  final dest = await FilePicker.platform.saveFile(fileName: fileName);
  if (dest == null) return null;
  await copyAndVerify(sourcePath, dest);
  return dest;
}

/// [FilePickerService] over the system file picker (Android + desktop arms).
class FilePickerImpl implements FilePickerService {
  /// [openFiles] defaults to the real plugin; tests inject a scripted
  /// double. [openImages] is the image-only twin (same injectable shape).
  /// [saveAs] is the save-dialog twin used by the download surfaces.
  FilePickerImpl({
    OpenFiles? openFiles,
    OpenFiles? openImages,
    SaveFileAs? saveAs,
  })  : _openFiles = openFiles ?? _openPlatformFiles,
        _openImages = openImages ?? _openPlatformImages,
        _saveAs = saveAs ?? _openPlatformSaveAs;

  final OpenFiles _openFiles;
  final OpenFiles _openImages;
  final SaveFileAs _saveAs;

  List<PickedFile> _map(List<FilePickerEntry>? entries) {
    if (entries == null) return const [];
    return [
      for (final entry in entries)
        // A content URI with no path cannot be streamed by the send pipeline.
        if (entry.path != null && entry.path!.isNotEmpty)
          PickedFile(
            path: entry.path!,
            name: entry.name,
            size: entry.size,
            bytes: entry.bytes == null ? null : Uint8List.fromList(entry.bytes!),
          ),
    ];
  }

  @override
  Future<List<PickedFile>> pickMultiple() async => _map(await _openFiles());

  @override
  Future<List<PickedFile>> pickImages() async => _map(await _openImages());

  @override
  Future<String?> saveFileAs({
    required String fileName,
    required String sourcePath,
  }) =>
      _saveAs(fileName: fileName, sourcePath: sourcePath);
}
