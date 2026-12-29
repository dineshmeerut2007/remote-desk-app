import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../models/connection_profile.dart';
import 'rdp_protocol.dart';
import 'validators.dart';

export 'rdp_protocol.dart' show RdpProbeResult, RdpProtocol;

/// Flutter wrapper around [RdpProtocol] adding native Android/iOS bridge calls
/// (`openUri`, `shareRdpFile`, and `connectFreeRdp`).
class RdpService {
  RdpService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.remotedesk/rdp');

  final MethodChannel _channel;

  static Future<RdpProbeResult> probeConnection({
    required String host,
    required int port,
    Duration timeout = const Duration(seconds: 6),
  }) =>
      RdpProtocol.probeConnection(host: host, port: port, timeout: timeout);

  static Uint8List buildX224ConnectionRequest() =>
      RdpProtocol.buildX224ConnectionRequest();

  static RdpProbeResult parseX224Response(Uint8List bytes, int latencyMs) =>
      RdpProtocol.parseX224Response(bytes, latencyMs);

  static String generateRdpFile(ConnectionProfile profile) =>
      RdpProtocol.generateRdpFile(profile);

  /// Asks native Android/iOS code to open an `rdp://` or `vnc://` URI.
  Future<bool> launchExternalUri(ConnectionProfile profile) async {
    final uri = ConnectionValidators.buildLaunchUri(profile);
    try {
      final ok = await _channel.invokeMethod<bool>('openUri', {'uri': uri});
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Asks native Android/iOS code to save and share the generated `.rdp` file.
  Future<bool> shareRdpFile(ConnectionProfile profile) async {
    final content = generateRdpFile(profile);
    final safeName = profile.name
        .trim()
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final filename = '${safeName.isEmpty ? "connection" : safeName}.rdp';
    try {
      final ok = await _channel.invokeMethod<bool>('shareRdpFile', {
        'filename': filename,
        'content': content,
      });
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Hook for launching an embedded native FreeRDP session when linked.
  Future<bool> launchNativeFreeRdp({
    required ConnectionProfile profile,
    required String password,
  }) async {
    try {
      final ok = await _channel.invokeMethod<bool>('connectFreeRdp', {
        'host': ConnectionValidators.normalizeHost(profile.host),
        'port': profile.port,
        'username': profile.username.trim(),
        'domain': profile.domain.trim(),
        'password': password,
        'useTls': profile.useTls,
      });
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
