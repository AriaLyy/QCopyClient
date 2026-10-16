/// [FileOpener] backed by `open_filex` (Windows ShellExecute / macOS
/// `open` / Android FileProvider intent from one plugin).
library;

import 'package:open_filex/open_filex.dart';
import 'package:qcopy_app/domain/seams/file_opener.dart';

/// Plugin-backed system opener.
class OpenFilexOpener implements FileOpener {
  /// Creates the opener.
  const OpenFilexOpener();

  @override
  Future<bool> open(String path) async {
    final result = await OpenFilex.open(path);
    return result.type == ResultType.done;
  }
}
