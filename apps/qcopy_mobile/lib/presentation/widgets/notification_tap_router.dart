/// File-notification tap routing (T-34 / AC-T34-2 / US-T06 AC2).
///
/// Mounts above the Navigator (MaterialApp.builder) and listens to the
/// merged notification-tap stream (T-27 cold-start + foreground taps). A
/// tap on a file receipt routes to the file assistant; the tap payload's
/// storage key / dedup hash is the locator the assistant list (T-33) will
/// use to highlight the item. Non-file taps (progress notifications, T-29)
/// are ignored.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_mobile/data/platform/android_notifications.dart';
import 'package:qcopy_mobile/di/broadcast_providers.dart';
import 'package:qcopy_mobile/presentation/routes.dart';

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
    unawaited(navigator.pushNamed(Routes.assistant));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
