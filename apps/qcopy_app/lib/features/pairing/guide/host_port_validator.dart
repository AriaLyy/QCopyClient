// T-23 (§8 / UI §5.2): host:port format validator.
//
// Pure function that validates the hub address input. Accepts IPv4, IPv6,
// or DNS hostname, followed by a colon and a port in 1-65535. Used on
// focus-loss (unfocus) to show/hide the danger error text.
//
// This file is pure Dart (zero Flutter dependency).
library;

/// Validates a `host:port` string (UI design §5.2).
///
/// Returns `null` when valid, or an error-key reason when invalid.
/// Accepted formats:
///   - IPv4:port      e.g. `192.168.1.10:8443`
///   - [IPv6]:port    e.g. `[::1]:8443`
///   - hostname:port  e.g. `hub.local:8443`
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

  // Split on the LAST colon (IPv4 / hostname have no colons in the host part).
  final colonIndex = trimmed.lastIndexOf(':');
  if (colonIndex < 0) return false;
  final host = trimmed.substring(0, colonIndex);
  final port = int.tryParse(trimmed.substring(colonIndex + 1));

  if (!_isValidPort(port)) return false;
  if (host.isEmpty) return false;

  // Validate host: IPv4, or DNS hostname.
  return _isValidHost(host);
}

bool _isValidPort(int? port) {
  return port != null && port >= 1 && port <= 65535;
}

/// Builds the address a discovered hub pre-fills into the host:port field.
///
/// Bonjour / NSD report resolved hosts as FQDNs ending in the root label
/// (`hub.local.`). That trailing dot reads as an empty last label, so the
/// pre-filled address fails [isValidHostPort] — the hub rejects its own
/// discovery result.
String hostPortOf(String host, int port) =>
    '${host.endsWith('.') ? host.substring(0, host.length - 1) : host}:$port';

bool _isValidHost(String host) {
  // IPv4 dotted-quad.
  if (_isIPv4(host)) return true;
  // DNS hostname: letters, digits, hyphens, dots; each label ≤ 63 chars.
  if (_isHostname(host)) return true;
  return false;
}

bool _isIPv4(String host) {
  final parts = host.split('.');
  if (parts.length != 4) return false;
  for (final p in parts) {
    final n = int.tryParse(p);
    if (n == null || n < 0 || n > 255) return false;
    // Reject leading zeros like "01" to avoid octal ambiguity.
    if (p != n.toString()) return false;
  }
  return true;
}

bool _isHostname(String host) {
  if (host.isEmpty || host.length > 253) return false;
  final labels = host.split('.');
  for (final label in labels) {
    if (label.isEmpty || label.length > 63) return false;
    // RFC 1123: letters, digits, hyphens; must not start/end with hyphen.
    final valid = RegExp(r'^[a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?$');
    if (!valid.hasMatch(label)) return false;
  }
  return true;
}
