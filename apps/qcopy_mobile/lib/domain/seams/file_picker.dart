/// Mobile-only file-picker seam (tech design §3, DIP boundary).
///
/// Single entry point for multi-file selection (PM decision 2: file_picker is
/// the one and only pick entry). The concrete Android implementation lands in
/// T-33; iOS stays reserved for the next iteration.
///
/// This file is pure Dart (zero Flutter dependency).
library;

/// A file chosen by the user through the system picker.
class PickedFile {
  /// Creates a picked-file value.
  const PickedFile({required this.path, this.name, this.size});

  /// Absolute path of the picked file.
  final String path;

  /// Display name when known, else null.
  final String? name;

  /// Size in bytes when known, else null.
  final int? size;
}

/// Contract for the system file picker (DIP seam).
abstract class FilePickerService {
  /// Opens the system picker allowing multiple selection; empty when the
  /// user cancels.
  Future<List<PickedFile>> pickMultiple();
}
