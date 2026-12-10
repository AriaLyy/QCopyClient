/// Android near-field share adapter — share_plus (AirDrop equivalent).
///
/// Implements the [NearbyShare] domain seam by summoning the system share
/// sheet (`Intent.ACTION_SEND` through `Intent.createChooser`, content URI
/// handed over by share_plus' own FileProvider). Quick Share (Android 13+) /
/// Nearby Share is a share-sheet target, so the nearby-device list the user
/// expects comes from the OS rather than from anything this app draws.
///
/// The shared file must already carry its real filename: share_plus derives
/// the intent MIME type from the path extension and copies the file under that
/// same basename, so a content-addressed cache path would reach the receiver
/// as an extension-less `application/octet-stream`.
///
/// The returned future settles when the sheet closes (a chosen target or a
/// dismissal), and Android reports no delivery result — hence the contract's
/// "presented, not delivered" semantics. Any platform-side refusal maps to
/// `false`; the caller reports it.
///
/// iOS binds the same adapter to `UIActivityViewController` (AirDrop) once a
/// Runner exists; the desktop arms stay unbound.
library;

import 'package:qcopy_app/core/di/debug_log.dart' show logPipeline;
import 'package:qcopy_app/domain/seams/nearby_share.dart';
import 'package:qcopy_app/domain/usecases/file_clip_kind.dart';
import 'package:share_plus/share_plus.dart';

/// Explicit image MIME for [path] so Android's share Intent carries `image/*`
/// even for extensions `package:mime` does not map (e.g. `.heif`); non-image
/// paths return `null` so `share_plus` keeps its default lookup.
String? mimeForSharePath(String path) => imageMimeForFilename(path);

/// [NearbyShare] backed by the system share sheet.
class SharePlusNearbyShare implements NearbyShare {
  /// Creates the adapter.
  const SharePlusNearbyShare();

  @override
  Future<bool> shareFile(String path) async {
    try {
      await SharePlus.instance.share(
        ShareParams(files: [XFile(path, mimeType: mimeForSharePath(path))]),
      );
      return true;
    } on Object catch (e) {
      // The seam only reports "refused". Without this line a plugin that never
      // registered and an unreadable file look identical from the device.
      logPipeline('share.nearby', 'sheet refused: $e');
      return false;
    }
  }
}
