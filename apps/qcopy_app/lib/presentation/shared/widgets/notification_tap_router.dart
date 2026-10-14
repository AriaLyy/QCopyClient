/// File-notification tap routing (T-34 / AC-T34-2 / US-T06 AC2).
///
/// Mounts above the Navigator (MaterialApp.builder) and listens to the
/// merged notification-tap stream (T-27 cold-start + foreground taps). A
/// tap on a file receipt routes to the file assistant AND surfaces the tap
/// payload's storage key / dedup hash through [assistantFocusKeyProvider]
/// — the locator the assistant list (T-33) uses to scroll + pulse the
/// matching row (US-T06 AC2 / AC-T34-2). Non-file taps (progress
/// notifications, T-29) are ignored.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/platform/mobile/android_notifications.dart';
import 'package:qcopy_app/core/di/broadcast_providers.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart';

/// Burst-throttle for navigation (flutter-dev 规范: 按钮防抖 — repeated taps
/// on the same notification must not stack assistant routes).
const Duration _tapNavigationThrottle = Duration(seconds: 1);

/// Whether [tap] belongs to a file receipt (assistant deep-link).
@visibleForTesting
bool isFileTap(NotificationTap tap) {
  final raw = tap.rawPayload;
  if (raw == null || raw.isEmpty) {
    // Legacy/payload-less taps still route when they carry a locator.
    return tap.storageKey != null;
  }
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      final kind = decoded['kind'];
      if (kind == 'file') return true;
      if (kind != null) return false;
    }
  } on FormatException {
    // Fall through to the locator heuristic.
  }
  return tap.storageKey != null;
}

/// Extracts the assistant focus locator from a file tap: the payload's
/// dedup hash (assistant row identity) with the storage key as fallback.
///
/// Parses [NotificationTap.rawPayload] itself — mirroring [isFileTap] —
/// because the tap event may arrive with the raw payload alone (legacy
/// producers bypass the adapter's pre-parse).
@visibleForTesting
String? focusLocator(NotificationTap tap) {
  final raw = tap.rawPayload;
  if (raw != null && raw.isNotEmpty) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final dedupHash = decoded['dedupHash'] as String?;
        final storageKey = decoded['storageKey'] as String?;
        if (dedupHash != null && dedupHash.isNotEmpty) return dedupHash;
        if (storageKey != null && storageKey.isNotEmpty) return storageKey;
      }
    } on FormatException {
      // Fall through to the pre-parsed fields.
    }
  }
  return tap.dedupHash ?? tap.storageKey;
}

/// Routes file-notification taps to the assistant page.
class NotificationTapRouter extends ConsumerStatefulWidget {
  /// Constructs the router.
  const NotificationTapRouter({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  /// The app's navigator key (the router sits above the Navigator and
  /// cannot use Navigator.of — its context is outside the stack).
  final GlobalKey<NavigatorState> navigatorKey;

  /// The wrapped app content.
  final Widget child;

  @override
  ConsumerState<NotificationTapRouter> createState() =>
      _NotificationTapRouterState();
}

class _NotificationTapRouterState extends ConsumerState<NotificationTapRouter> {
  DateTime? _lastNavigation;

  @override
  void initState() {
    super.initState();
    ref.listenManual(notificationTapsProvider, (_, next) {
      next.whenData(_handleTap);
    });
  }

  void _handleTap(NotificationTap tap) {
    if (!isFileTap(tap)) return;
    final now = DateTime.now();
    final last = _lastNavigation;
    if (last != null && now.difference(last) < _tapNavigationThrottle) return;
    _lastNavigation = now;

    final navigator = widget.navigatorKey.currentState;
    if (navigator == null) return;

    // US-T06 AC2 / AC-T34-2 (跳文件助手并定位): the tap payload's locator
    // must not be discarded — surface it so the assistant can scroll +
    // pulse the matching row. Merged summaries carry no locator; the page
    // then just lands on the list.
    final locator = focusLocator(tap);
    if (locator != null) {
      ref.read(assistantFocusKeyProvider.notifier).state = locator;
    }
    unawaited(navigator.pushNamed(Routes.assistant));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
