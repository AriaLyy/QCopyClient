// SharePlusNearbyShare MIME helper tests.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/mobile/share_plus_nearby_share.dart';

void main() {
  group('mimeForSharePath', () {
    test('maps image extensions (case-insensitive) to explicit image/* MIME',
        () {
      expect(mimeForSharePath('/tmp/clipboard-image.png'), 'image/png');
      expect(mimeForSharePath('/tmp/photo.JPG'), 'image/jpeg');
      expect(mimeForSharePath('/tmp/photo.jpeg'), 'image/jpeg');
      expect(mimeForSharePath('/tmp/anim.webp'), 'image/webp');
      expect(mimeForSharePath('/tmp/anim.gif'), 'image/gif');
      expect(mimeForSharePath('/tmp/shot.heic'), 'image/heic');
      expect(mimeForSharePath('/tmp/shot.heif'), 'image/heic');
      expect(mimeForSharePath('/tmp/shot.avif'), 'image/avif');
      expect(mimeForSharePath('/tmp/shot.bmp'), 'image/bmp');
    });

    test('returns null for non-image or extension-less paths (share_plus default)',
        () {
      expect(mimeForSharePath('/tmp/report.pdf'), isNull);
      expect(mimeForSharePath('/tmp/clipboard-image'), isNull);
    });
  });
}
