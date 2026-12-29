import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../models/connection_profile.dart';
import 'validators.dart';

/// Result of a real TCP + X.224 (`RDP_NEG_REQ`) handshake probe.
class RdpProbeResult {
  const RdpProbeResult({
    required this.reachable,
    required this.latencyMs,
    required this.securityProtocol,
    required this.message,
    this.failureCode,
  });

  final bool reachable;
  final int latencyMs;
  final String securityProtocol;
  final String message;
  final int? failureCode;
}

/// Pure-Dart RDP X.224 handshake probe and `.rdp` configuration generator.
class RdpProtocol {
  /// Sends a real TPKT + X.224 Connection Request with `RDP_NEG_REQ` requesting
  /// Standard RDP / TLS / CredSSP (NLA) and parses the server response.
  static Future<RdpProbeResult> probeConnection({
    required String host,
    required int port,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final normalizedHost = ConnectionValidators.normalizeHost(host);
    final stopwatch = Stopwatch()..start();
    Socket? socket;
    try {
      socket = await Socket.connect(
        normalizedHost,
        port,
        timeout: timeout,
      );

      socket.add(buildX224ConnectionRequest());
      await socket.flush();

      final response = await socket.first.timeout(timeout);
      stopwatch.stop();
      return parseX224Response(
        Uint8List.fromList(response),
        stopwatch.elapsedMilliseconds,
      );
    } on SocketException catch (e) {
      stopwatch.stop();
      return RdpProbeResult(
        reachable: false,
        latencyMs: stopwatch.elapsedMilliseconds,
        securityProtocol: 'Unreachable',
        message: 'TCP connection failed (${e.message})',
      );
    } on TimeoutException {
      stopwatch.stop();
      return RdpProbeResult(
        reachable: false,
        latencyMs: stopwatch.elapsedMilliseconds,
        securityProtocol: 'Timeout',
        message: 'No RDP response from $normalizedHost:$port',
      );
    } catch (e) {
      stopwatch.stop();
      return RdpProbeResult(
        reachable: false,
        latencyMs: stopwatch.elapsedMilliseconds,
        securityProtocol: 'Error',
        message: 'RDP probe error: $e',
      );
    } finally {
      await socket?.close();
      socket?.destroy();
    }
  }

  /// Builds a valid 19-byte TPKT + X.224 Connection Request packet with
  /// `RDP_NEG_REQ` (requestedProtocols = SSL | HYBRID / NLA).
  static Uint8List buildX224ConnectionRequest() {
    return Uint8List.fromList([
      // TPKT Header (4 bytes)
      0x03, 0x00, 0x00, 0x13,
      // X.224 Connection Request TPDU (7 bytes)
      0x0E, 0xE0, 0x00, 0x00, 0x00, 0x00, 0x00,
      // RDP_NEG_REQ (8 bytes)
      0x01, 0x00, 0x08, 0x00, 0x03, 0x00, 0x00, 0x00,
    ]);
  }

  /// Parses a TPKT + X.224 Connection Confirm (`0xD0`) response packet.
  static RdpProbeResult parseX224Response(Uint8List bytes, int latencyMs) {
    if (bytes.length < 11) {
      return RdpProbeResult(
        reachable: false,
        latencyMs: latencyMs,
        securityProtocol: 'Unknown',
        message: 'Short X.224 response (${bytes.length} bytes)',
      );
    }

    final isTpkt = bytes[0] == 0x03;
    final pduType = bytes[5] & 0xF0;
    if (!isTpkt || pduType != 0xD0) {
      return RdpProbeResult(
        reachable: false,
        latencyMs: latencyMs,
        securityProtocol: 'Non-RDP',
        message: 'Port responded, but did not send an RDP X.224 Confirm.',
      );
    }

    if (bytes.length >= 19) {
      final negType = bytes[11];
      final value = bytes[15] |
          (bytes[16] << 8) |
          (bytes[17] << 16) |
          (bytes[18] << 24);

      if (negType == 0x02) {
        final protoName = switch (value) {
          0x00 => 'Standard RDP Security',
          0x01 => 'TLS 1.2+ (SSL)',
          0x02 => 'CredSSP / NLA (Recommended)',
          0x04 => 'RDSTLS',
          0x08 => 'CredSSP + Early User Auth',
          _ => 'RDP Security (0x${value.toRadixString(16)})',
        };
        return RdpProbeResult(
          reachable: true,
          latencyMs: latencyMs,
          securityProtocol: protoName,
          message: 'RDP server ready — $protoName',
        );
      } else if (negType == 0x03) {
        final reason = switch (value) {
          1 => 'SSL required by server',
          2 => 'SSL not allowed by server',
          3 => 'Server certificate unavailable',
          5 => 'Hybrid / NLA required by server',
          _ => 'Negotiation failure code $value',
        };
        return RdpProbeResult(
          reachable: true,
          latencyMs: latencyMs,
          securityProtocol: 'NLA/SSL Required',
          message: 'RDP reachable: $reason',
          failureCode: value,
        );
      }
    }

    return RdpProbeResult(
      reachable: true,
      latencyMs: latencyMs,
      securityProtocol: 'Standard RDP',
      message: 'RDP X.224 handshake confirmed',
    );
  }

  /// Generates a standard Microsoft `.rdp` configuration file payload.
  static String generateRdpFile(ConnectionProfile profile) {
    final user = profile.qualifiedUsername;
    final lines = <String>[
      'full address:s:${profile.endpoint}',
      if (user.isNotEmpty) 'username:s:$user',
      'prompt for credentials:i:1',
      'enablecredsspsupport:i:${profile.useTls ? 1 : 0}',
      'authentication level:i:2',
      'negotiate security layer:i:1',
      'desktopwidth:i:${profile.width}',
      'desktopheight:i:${profile.height}',
      'session bpp:i:32',
      'compression:i:1',
      'audiomode:i:0',
      'smart sizing:i:1',
      'dynamic resolution:i:1',
      'screen mode id:i:2',
    ];
    return lines.join('\r\n');
  }
}
