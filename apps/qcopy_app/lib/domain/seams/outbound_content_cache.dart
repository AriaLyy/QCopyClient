/// Local content cache written BEFORE an outbound clip goes on the wire.
///
/// The send pipeline persists image bytes under their content hash first, so
/// the picture is already on this device (chat preview, retry after a failed
/// push, restart) before the hub is contacted at all.
library;

/// Persist-bytes-before-send seam.
abstract class OutboundContentCache {
  /// Caches [bytes] under their content hash (idempotent).
  Future<void> write(String dedupHash, List<int> bytes);
}
