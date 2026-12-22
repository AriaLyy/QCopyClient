
/// Chat bubble material tokens (B-final kit `.bub` / `.msg.*`).
abstract final class QCopyGlassChat {
  /// Full bubble corner radius (kit 20px).
  static const double bubbleRadius = 20;

  /// Tail-side corner radius (kit 7px).
  static const double bubbleTail = 7;

  /// Bubble inner padding (kit 10px 14px).
  static const double bubblePadX = 14;
  static const double bubblePadY = 10;

  /// Incoming-bubble hairline — light rgba(255,255,255,.75).
  static const Color bubbleInBorderLight = Color(0xC0FFFFFF);

  /// Incoming-bubble hairline — dark rgba(255,255,255,.13).
  static const Color bubbleInBorderDark = Color(0x21FFFFFF);

  /// Incoming-bubble drop shadow — light rgba(15,23,42,.07).
  static const Color bubbleInShadowLight = Color(0x120F172A);

  /// Incoming-bubble drop shadow — dark rgba(0,0,0,.35).
  static const Color bubbleInShadowDark = Color(0x59000000);

  /// Outgoing-bubble shadow — light rgba(37,99,235,.75).
  static const Color bubbleOutShadowLight = Color(0xC02563EB);

  /// Outgoing meta text on the brand gradient — rgba(255,255,255,.8).
  static const Color bubbleOutMetaLight = Color(0xCCFFFFFF);

  /// File-bubble min width (kit `.filebub` 250px).
  static const double fileBubbleMinWidth = 250;

  /// File-bubble radius (kit 18px).
  static const double fileBubbleRadius = 18;
}
