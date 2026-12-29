import '../models/connection_profile.dart';

/// Strict input validators for remote desktop server addresses, ports,
/// and authentication credentials.
class ConnectionValidators {
  static final RegExp _ipv4Regex = RegExp(
    r'^(25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(\.(25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)){3}$',
  );

  static final RegExp _hostnameLabelRegex = RegExp(
    r'^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$',
  );

  /// Validates an IPv4 address strictly (each octet 0–255).
  static bool isValidIpv4(String input) => _ipv4Regex.hasMatch(input.trim());

  /// Validates an IPv6 address (full, compressed `::`, or IPv4-mapped).
  static bool isValidIpv6(String input) {
    var value = input.trim();
    if (value.startsWith('[') && value.endsWith(']')) {
      value = value.substring(1, value.length - 1);
    }
    if (value.isEmpty || !value.contains(':')) return false;

    // Strip optional zone ID (e.g. fe80::1%eth0).
    final zoneIndex = value.indexOf('%');
    if (zoneIndex != -1) {
      if (zoneIndex == value.length - 1) return false;
      value = value.substring(0, zoneIndex);
    }

    final parts = value.split('::');
    if (parts.length > 2) return false;

    final left = parts[0].isEmpty ? <String>[] : parts[0].split(':');
    final right =
        parts.length == 2 && parts[1].isNotEmpty ? parts[1].split(':') : <String>[];

    bool validHextet(String h) =>
        h.length >= 1 && h.length <= 4 && RegExp(r'^[0-9A-Fa-f]+$').hasMatch(h);

    // Support trailing IPv4-mapped form like ::ffff:192.0.2.128.
    var ipv4SuffixGroups = 0;
    if (right.isNotEmpty && right.last.contains('.')) {
      if (!isValidIpv4(right.removeLast())) return false;
      ipv4SuffixGroups = 2;
    } else if (parts.length == 1 && left.isNotEmpty && left.last.contains('.')) {
      if (!isValidIpv4(left.removeLast())) return false;
      ipv4SuffixGroups = 2;
    }

    if (!left.every(validHextet) || !right.every(validHextet)) return false;

    final totalGroups = left.length + right.length + ipv4SuffixGroups;
    if (parts.length == 1) return totalGroups == 8;
    return totalGroups < 8;
  }

  /// Validates an RFC 1123 hostname (also accepts valid IPv4/IPv6).
  static bool isValidHostname(String input) {
    final value = input.trim();
    if (value.isEmpty || value.length > 253) return false;
    if (isValidIpv4(value) || isValidIpv6(value)) return true;
    final labels = value.split('.');
    return labels.every(_hostnameLabelRegex.hasMatch);
  }

  /// Form validator for server address respecting [AddressMode].
  static String? validateHost(String? raw, AddressMode mode) {
    final value = raw?.trim() ?? '';
    if (value.isEmpty) {
      return 'Server address / IP आवश्यक है';
    }
    switch (mode) {
      case AddressMode.ipv4:
        if (!isValidIpv4(value)) {
          return 'सही IPv4 डालें (जैसे 192.168.1.10)';
        }
        return null;
      case AddressMode.ipv6:
        if (!isValidIpv6(value)) {
          return 'सही IPv6 डालें (जैसे fe80::1)';
        }
        return null;
      case AddressMode.hostname:
        if (!isValidHostname(value)) {
          return 'सही hostname या IP address डालें';
        }
        return null;
    }
  }

  /// Strips optional surrounding brackets from IPv6 addresses for sockets.
  static String normalizeHost(String raw) {
    final value = raw.trim();
    if (value.startsWith('[') && value.endsWith(']')) {
      return value.substring(1, value.length - 1);
    }
    return value;
  }

  /// Form validator for TCP port numbers (1–65535).
  static String? validatePort(String? raw) {
    final value = raw?.trim() ?? '';
    if (value.isEmpty) return 'Port number आवश्यक है';
    final port = int.tryParse(value);
    if (port == null || port < 1 || port > 65535) {
      return 'Port 1 से 65535 के बीच होना चाहिए';
    }
    return null;
  }

  /// Form validator for username.
  /// RDP requires a username; VNC allows blank username (password-only auth).
  static String? validateUsername(String? raw, RemoteProtocol protocol) {
    final value = raw?.trim() ?? '';
    if (protocol == RemoteProtocol.rdp && value.isEmpty) {
      return 'RDP के लिए Username आवश्यक है';
    }
    if (value.length > 256) {
      return 'Username बहुत लंबा है';
    }
    return null;
  }

  /// Form validator for password (optional for open/prompted sessions).
  static String? validatePassword(String? raw, {bool required = false}) {
    final value = raw ?? '';
    if (required && value.isEmpty) {
      return 'Password आवश्यक है';
    }
    return null;
  }

  /// Formats an endpoint URI for external handoff (`rdp://` or `vnc://`).
  static String buildLaunchUri(ConnectionProfile profile) {
    final scheme = profile.protocol == RemoteProtocol.rdp ? 'rdp' : 'vnc';
    final host = profile.host.trim();
    final isBareIpv6 = host.contains(':') && !host.startsWith('[');
    final formattedHost = isBareIpv6 ? '[$host]' : host;
    final user = profile.qualifiedUsername;
    if (user.isNotEmpty) {
      final encodedUser = Uri.encodeComponent(user);
      return '$scheme://$encodedUser@$formattedHost:${profile.port}';
    }
    return '$scheme://$formattedHost:${profile.port}';
  }
}
