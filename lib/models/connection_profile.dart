/// Supported remote desktop protocols.
enum RemoteProtocol {
  rdp,
  vnc;

  String get label => this == RemoteProtocol.rdp ? 'RDP' : 'VNC';

  int get defaultPort => this == RemoteProtocol.rdp ? 3389 : 5900;

  String get subtitle => this == RemoteProtocol.rdp
      ? 'Windows Remote Desktop'
      : 'RFB / VNC Server';

  static RemoteProtocol fromName(String? value) {
    return value?.toLowerCase() == 'vnc'
        ? RemoteProtocol.vnc
        : RemoteProtocol.rdp;
  }
}

/// Server address input mode shown in the connection form.
enum AddressMode {
  ipv4,
  ipv6,
  hostname;

  String get label {
    switch (this) {
      case AddressMode.ipv4:
        return 'IPv4';
      case AddressMode.ipv6:
        return 'IPv6';
      case AddressMode.hostname:
        return 'Host';
    }
  }

  String get hint {
    switch (this) {
      case AddressMode.ipv4:
        return '192.168.1.10';
      case AddressMode.ipv6:
        return 'fe80::1';
      case AddressMode.hostname:
        return 'desktop.example.com';
    }
  }

  static AddressMode fromName(String? value) {
    switch (value?.toLowerCase()) {
      case 'ipv6':
        return AddressMode.ipv6;
      case 'hostname':
        return AddressMode.hostname;
      default:
        return AddressMode.ipv4;
    }
  }
}

/// Connection configuration stored in profile metadata.
///
/// NOTE: Passwords are never persisted inside [toJson]; they are saved
/// separately through [CredentialStore] (Android Keystore / iOS Keychain).
class ConnectionProfile {
  ConnectionProfile({
    required this.id,
    required this.name,
    required this.protocol,
    required this.addressMode,
    required this.host,
    required this.port,
    required this.username,
    this.domain = '',
    this.savePassword = true,
    this.useTls = true,
    this.width = 1280,
    this.height = 720,
    DateTime? lastConnectedAt,
  }) : lastConnectedAt = lastConnectedAt ?? DateTime.now();

  final String id;
  final String name;
  final RemoteProtocol protocol;
  final AddressMode addressMode;
  final String host;
  final int port;
  final String username;
  final String domain;
  final bool savePassword;
  final bool useTls;
  final int width;
  final int height;
  final DateTime lastConnectedAt;

  /// Returns `host:port`, bracketing raw IPv6 literals.
  String get endpoint {
    final trimmed = host.trim();
    final isBareIpv6 = trimmed.contains(':') && !trimmed.startsWith('[');
    final formattedHost = isBareIpv6 ? '[$trimmed]' : trimmed;
    return '$formattedHost:$port';
  }

  /// Effective username string including domain prefix for RDP when present.
  String get qualifiedUsername {
    final user = username.trim();
    final dom = domain.trim();
    if (protocol == RemoteProtocol.rdp && dom.isNotEmpty && user.isNotEmpty) {
      return '$dom\\$user';
    }
    return user;
  }

  ConnectionProfile copyWith({
    String? id,
    String? name,
    RemoteProtocol? protocol,
    AddressMode? addressMode,
    String? host,
    int? port,
    String? username,
    String? domain,
    bool? savePassword,
    bool? useTls,
    int? width,
    int? height,
    DateTime? lastConnectedAt,
  }) {
    return ConnectionProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      protocol: protocol ?? this.protocol,
      addressMode: addressMode ?? this.addressMode,
      host: host ?? this.host,
      port: port ?? this.port,
      username: username ?? this.username,
      domain: domain ?? this.domain,
      savePassword: savePassword ?? this.savePassword,
      useTls: useTls ?? this.useTls,
      width: width ?? this.width,
      height: height ?? this.height,
      lastConnectedAt: lastConnectedAt ?? this.lastConnectedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'protocol': protocol.name,
        'addressMode': addressMode.name,
        'host': host,
        'port': port,
        'username': username,
        'domain': domain,
        'savePassword': savePassword,
        'useTls': useTls,
        'width': width,
        'height': height,
        'lastConnectedAt': lastConnectedAt.toIso8601String(),
      };

  factory ConnectionProfile.fromJson(Map<String, dynamic> json) {
    final proto = RemoteProtocol.fromName(json['protocol'] as String?);
    return ConnectionProfile(
      id: json['id'] as String? ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      name: json['name'] as String? ?? 'Remote PC',
      protocol: proto,
      addressMode: AddressMode.fromName(json['addressMode'] as String?),
      host: json['host'] as String? ?? '',
      port: (json['port'] as num?)?.toInt() ?? proto.defaultPort,
      username: json['username'] as String? ?? '',
      domain: json['domain'] as String? ?? '',
      savePassword: json['savePassword'] as bool? ?? true,
      useTls: json['useTls'] as bool? ?? true,
      width: (json['width'] as num?)?.toInt() ?? 1280,
      height: (json['height'] as num?)?.toInt() ?? 720,
      lastConnectedAt: DateTime.tryParse(
            json['lastConnectedAt'] as String? ?? '',
          ) ??
          DateTime.now(),
    );
  }
}
