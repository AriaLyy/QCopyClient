// T-29 (AC-T29-1): AndroidManifest share-intent declarations.
//
// The manifest is a build input the analyzer never type-checks, so its share
// surface is guarded by parsing the checked-in XML and asserting the
// SEND / SEND_MULTIPLE intent filters and their MIME data declarations.
// On-device presence in the system share menu is carried by the T-37
// checklist (adb am start -a android.intent.action.SEND).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Minimal intent-filter model extracted by the parser below.
class _IntentFilter {
  _IntentFilter(this.actions, this.categories, this.mimeTypes);

  final Set<String> actions;
  final Set<String> categories;
  final Set<String> mimeTypes;
}

/// Extracts every intent-filter block of the main AndroidManifest.xml.
///
/// Deliberately regex-based (the manifest is repo-controlled, machine-written
/// XML): nested tags inside an intent-filter are flat (action/category/data),
/// so a non-greedy block scan is exact here.
List<_IntentFilter> _parseIntentFilters(String manifest) {
  final filters = <_IntentFilter>[];
  final blockPattern = RegExp(r'<intent-filter(?:\s[^>]*)?>([\s\S]*?)</intent-filter>', caseSensitive: false);
  for (final match in blockPattern.allMatches(manifest)) {
    final body = match.group(1)!;
    String attribute(String tag, String attr) {
      final m = RegExp('<$tag\\b[^>]*$attr="([^"]+)"[^>]*/?>', caseSensitive: false).firstMatch(body);
      return m?.group(1) ?? '';
    }

    final actions = RegExp('android:name="([^"]+)"', caseSensitive: false)
        .allMatches(RegExp('<action\\b[\\s\\S]*?/>', caseSensitive: false).stringMatch(body) ?? '')
        .map((m) => m.group(1)!)
        .toSet();
    final categories = RegExp('android:name="([^"]+)"', caseSensitive: false)
        .allMatches(RegExp('<category\\b[\\s\\S]*?/>', caseSensitive: false).stringMatch(body) ?? '')
        .map((m) => m.group(1)!)
        .toSet();
    final mimeTypes = RegExp('android:mimeType="([^"]+)"', caseSensitive: false)
        .allMatches(body)
        .map((m) => m.group(1)!)
        .toSet();
    // Touch helper so the analyzer keeps it meaningful for future extensions.
    assert(attribute('action', 'android:name') == '' || actions.isNotEmpty);
    filters.add(_IntentFilter(actions, categories, mimeTypes));
  }
  return filters;
}

void main() {
  final manifestFile = File('android/app/src/main/AndroidManifest.xml');

  setUpAll(() {
    expect(manifestFile.existsSync(), isTrue, reason: 'main AndroidManifest.xml must exist');
  });

  group('AC-T29-1 share intent filters', () {
    late List<_IntentFilter> filters;

    setUpAll(() {
      filters = _parseIntentFilters(manifestFile.readAsStringSync());
    });

    test('registers ACTION_SEND for text/plain, image/* and application/*', () {
      final send = filters.where((f) => f.actions.contains('android.intent.action.SEND')).toList();
      expect(send, isNotEmpty, reason: 'no SEND intent filter declared');

      final sendMimes = send.expand((f) => f.mimeTypes).toSet();
      expect(sendMimes, containsAll(['text/plain', 'image/*', 'application/*']));
    });

    test('registers ACTION_SEND_MULTIPLE for text/plain, image/* and application/*', () {
      final sendMultiple = filters
          .where((f) => f.actions.contains('android.intent.action.SEND_MULTIPLE'))
          .toList();
      expect(sendMultiple, isNotEmpty, reason: 'no SEND_MULTIPLE intent filter declared');

      final mimes = sendMultiple.expand((f) => f.mimeTypes).toSet();
      expect(mimes, containsAll(['text/plain', 'image/*', 'application/*']));
    });

    test('share filters are DEFAULT-category (appear in the system share menu)', () {
      final shareFilters = filters
          .where((f) =>
              f.actions.contains('android.intent.action.SEND') ||
              f.actions.contains('android.intent.action.SEND_MULTIPLE'))
          .toList();
      expect(shareFilters, isNotEmpty);
      for (final filter in shareFilters) {
        expect(
          filter.categories,
          contains('android.intent.category.DEFAULT'),
          reason: 'share filter ${filter.actions} must declare CATEGORY_DEFAULT',
        );
      }
    });

    test('launcher filter stays intact (regression guard)', () {
      final launcher = filters.where((f) => f.actions.contains('android.intent.action.MAIN')).toList();
      expect(launcher, hasLength(1));
      expect(launcher.single.categories, contains('android.intent.category.LAUNCHER'));
    });
  });
}
