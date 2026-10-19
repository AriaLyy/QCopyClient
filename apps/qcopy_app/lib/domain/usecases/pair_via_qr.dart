// Shared pairing-persistence contracts and host:port validation.
//
// These abstractions outlived the retired REST SPAKE2 flow: the pairing
// guide (LAN PAIR_BY_CODE) and the settings / startup wiring persist the
// pairing outcomes through them, and the settings host:port field reuses
// the same validation the pairing forms did.
//
// This file is pure Dart (zero Flutter dependency).
library;

// ---------------------------------------------------------------------------
// Pairing-result persistence contracts
// ---------------------------------------------------------------------------

/// Persistence for the hub-assigned device_id (US-T08 AC5: saved on success,
/// reused by later connections and the needs-pairing gate).
abstract class DeviceIdStore {
  Future<String?> read();
  Future<void> write(String deviceId);
}

/// Persistence for the paired hub address `host:port` (T-37): saved on
/// pairing success so the startup wiring can rebuild the session config
/// across restarts without re-pairing.
abstract class HubAddressStore {
  Future<String?> read();
  Future<void> write(String hostPort);
}

/// Persistence for the paired hub certificate PEM (T-37 W7): saved on
/// pairing success so the TLS pinning can rebuild its SecurityContext
/// across restarts without re-pairing.
abstract class ServerCertStore {
  Future<String?> read();
  Future<void> write(String pem);
}

// ---------------------------------------------------------------------------
// host:port validation (UI §5.2 step-f1)
// ---------------------------------------------------------------------------

/// Validates a `host:port` string: IPv4, bracketed IPv6 or DNS hostname,
/// with a port in 1..65535 (mono input, focus-loss validation).
bool isValidHostPort(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return false;

  // IPv6 bracketed form: [addr]:port
  if (trimmed.startsWith('[')) {
    final close = trimmed.indexOf(']');
    if (close < 0) return false;
    final host = trimmed.substring(1, close);
    final rest = trimmed.substring(close + 1);
    if (!rest.startsWith(':')) return false;
    final port = int.tryParse(rest.substring(1));
    return _isValidPort(port) && host.isNotEmpty;
  }

  // Split on the LAST colon — IPv4 / hostname hosts carry no colon.
  final colonIndex = trimmed.lastIndexOf(':');
  if (colonIndex < 0) return false;
  final host = trimmed.substring(0, colonIndex);
  final port = int.tryParse(trimmed.substring(colonIndex + 1));
  if (!_isValidPort(port)) return false;
  if (host.isEmpty) return false;
  return _isIPv4(host) || _isHostname(host);
}

bool _isValidPort(int? port) => port != null && port >= 1 && port <= 65535;

bool _isIPv4(String host) {
  final parts = host.split('.');
  if (parts.length != 4) return false;
  for (final part in parts) {
    final value = int.tryParse(part);
    if (value == null || value < 0 || value > 255) return false;
    // Reject leading zeros ("01") to avoid octal ambiguity.
    if (part != value.toString()) return false;
  }
  return true;
}

bool _isHostname(String host) {
  if (host.isEmpty || host.length > 253) return false;
  final labels = host.split('.');
  for (final label in labels) {
    if (label.isEmpty || label.length > 63) return false;
    final valid = RegExp(r'^[a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?$');
    if (!valid.hasMatch(label)) return false;
  }
  return true;
}

/// Splits a validated `host:port` into its parts (null = unparsable).
///
/// Mirrors [isValidHostPort]'s bracketed-IPv6 handling so a stored address
/// round-trips back into the pairing endpoint the same way it was typed.
(String host, int port)? parseHostPort(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return null;

  if (trimmed.startsWith('[')) {
    final close = trimmed.indexOf(']');
    if (close < 0) return null;
    final host = trimmed.substring(1, close);
    final rest = trimmed.substring(close + 1);
    if (host.isEmpty || !rest.startsWith(':')) return null;
    final port = int.tryParse(rest.substring(1));
    if (!_isValidPort(port)) return null;
    return (host, port!);
  }

  final colonIndex = trimmed.lastIndexOf(':');
  if (colonIndex <= 0 || colonIndex == trimmed.length - 1) return null;
  final host = trimmed.substring(0, colonIndex);
  final port = int.tryParse(trimmed.substring(colonIndex + 1));
  if (!_isValidPort(port)) return null;
  return (host, port!);
}
