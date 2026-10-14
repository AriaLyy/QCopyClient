/// Mobile-only file-picker seam (tech design §3, DIP boundary).
///
/// Two entry points (PM decision 2: file_picker is the one and only pick
/// entry):
///   * [FilePickerService.pickMultiple] — the chat composer's 发送文件
///     entry; paths only, so large picks never land in the Dart heap.
///   * [FilePickerService.pickImages] — the chat composer's 发送图片 entry;
///     image-only selection WITH raw bytes, because images travel through
///     `ClipSendService.sendImageBytes` (the desktop parity path) instead
///     of the file streaming route.
///
/// The concrete implementation lands in `platform/shared/file_picker_impl`
/// (T-33); iOS stays reserved for the next iteration.
///
/// This file is pure Dart apart from the typed-data bytes carrier.
library;

import 'dart:typed_data';

/// A file chosen by the user through the system picker.
class PickedFile {
  /// Creates a picked-file value.
  const PickedFile({required this.path, this.name, this.size, this.bytes});

  /// Absolute path of the picked file.
  final String path;

  /// Display name when known, else null.
  final String? name;

  /// Size in bytes when known, else null.
  final int? size;

  /// Raw content, populated only by picks that load data (the image-only
  /// entry, so `sendImageBytes` can run without a second disk read); null
  /// for path-only picks.
  final Uint8List? bytes;
}

/// Contract for the system file picker (DIP seam).
abstract class FilePickerService {
  /// Opens the system picker allowing multiple selection; empty when the
  /// user cancels.
  Future<List<PickedFile>> pickMultiple();

  /// Opens the system picker restricted to images, returning the picked
  /// pictures with their raw bytes ([PickedFile.bytes]); empty when the
  /// user cancels.
  Future<List<PickedFile>> pickImages();

  /// Opens the system SAVE dialog for [fileName] and writes the content of
  /// [sourcePath] to the chosen location. Returns the saved path, or null
  /// when the user cancels.
  ///
  /// Platform arms: desktop picks a path and the file is streamed there;
  /// Android/iOS hand the bytes to SAF/the document picker (the plugin
  /// requires bytes on mobile).
  Future<String?> saveFileAs({
    required String fileName,
    required String sourcePath,
  });
}
