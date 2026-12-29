import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'des_cipher.dart';
import 'validators.dart';

/// Framebuffer update metadata emitted by [VncClient].
class VncFrame {
  VncFrame({
    required this.width,
    required this.height,
    required this.rgbaPixels,
    required this.updatedAt,
  });

  final int width;
  final int height;
  final Uint8List rgbaPixels;
  final DateTime updatedAt;
}

/// Exception raised during VNC (RFB) connection or authentication.
class VncException implements Exception {
  VncException(this.message);
  final String message;

  @override
  String toString() => 'VncException: $message';
}

/// Pure-Dart VNC (RFB 3.3 / 3.8) TCP client supporting:
/// - IPv4, IPv6, and hostname endpoints
/// - None (type 1) and VNC DES Password Auth (type 2)
/// - 32-bit RGBA Raw framebuffer decoding & DesktopSize updates
/// - Pointer (mouse) and KeyEvent (including Ctrl+Alt+Del) input
class VncClient {
  Socket? _socket;
  final BytesBuilder _buffer = BytesBuilder(copy: false);
  final StreamController<VncFrame> _frameController =
      StreamController<VncFrame>.broadcast();
  final StreamController<String> _statusController =
      StreamController<String>.broadcast();
  final List<_ByteWaiter> _waiters = [];

  int _width = 0;
  int _height = 0;
  String _desktopName = '';
  int _latencyMs = 0;
  bool _connected = false;
  bool _closing = false;
  Uint8List _rgba = Uint8List(0);
  StreamSubscription<Uint8List>? _subscription;

  static const int _secNone = 1;
  static const int _secVncAuth = 2;
  static const int _encRaw = 0;
  static const int _encDesktopSize = -223;

  // Common X11 keysyms for special keys.
  static const int keyReturn = 0xFF0D;
  static const int keyEscape = 0xFF1B;
  static const int keyBackSpace = 0xFF08;
  static const int keyTab = 0xFF09;
  static const int keyDelete = 0xFFFF;
  static const int keyControlL = 0xFFE3;
  static const int keyAltL = 0xFFE9;
  static const int keySuperL = 0xFFEB;

  Stream<VncFrame> get frames => _frameController.stream;
  Stream<String> get status => _statusController.stream;
  bool get isConnected => _connected;
  int get width => _width;
  int get height => _height;
  String get desktopName => _desktopName;
  int get latencyMs => _latencyMs;

  /// Connects to a VNC server and completes RFB handshake + authentication.
  Future<void> connect({
    required String host,
    required int port,
    String password = '',
    bool shared = true,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    await disconnect();
    _closing = false;

    final normalizedHost = ConnectionValidators.normalizeHost(host);
    _statusController.add('Connecting to $normalizedHost:$port...');

    final stopwatch = Stopwatch()..start();
    final socket = await Socket.connect(
      normalizedHost,
      port,
      timeout: timeout,
    );
    stopwatch.stop();
    _latencyMs = stopwatch.elapsedMilliseconds;
    _socket = socket;

    _subscription = socket.listen(
      _onData,
      onError: (Object error) {
        _failWaiters(VncException('Socket error: $error'));
        _statusController.add('Connection error: $error');
        disconnect();
      },
      onDone: () {
        if (!_closing) {
          _failWaiters(VncException('Server closed connection'));
          _statusController.add('Disconnected by server');
        }
        _connected = false;
      },
      cancelOnError: false,
    );

    try {
      // 1. ProtocolVersion handshake
      final serverVerBytes = await _readExact(12, timeout: timeout);
      final serverVer = ascii.decode(serverVerBytes, allowInvalid: true);
      if (!serverVer.startsWith('RFB ')) {
        throw VncException('Invalid RFB server banner: $serverVer');
      }

      final minor = int.tryParse(serverVer.substring(8, 11)) ?? 3;
      final useRfb38 = minor >= 8;
      socket.add(ascii.encode(useRfb38 ? 'RFB 003.008\n' : 'RFB 003.003\n'));
      await socket.flush();

      // 2. Security negotiation
      int chosenSecurity;
      if (useRfb38) {
        final countBytes = await _readExact(1, timeout: timeout);
        final count = countBytes[0];
        if (count == 0) {
          final reason = await _readReason(timeout);
          throw VncException('Connection rejected: $reason');
        }
        final secTypes = await _readExact(count, timeout: timeout);
        if (secTypes.contains(_secVncAuth) && password.isNotEmpty) {
          chosenSecurity = _secVncAuth;
        } else if (secTypes.contains(_secNone)) {
          chosenSecurity = _secNone;
        } else if (secTypes.contains(_secVncAuth)) {
          chosenSecurity = _secVncAuth;
        } else {
          throw VncException(
            'Unsupported VNC security types: ${secTypes.join(", ")}. '
            'Enable VNC Password or None on the server.',
          );
        }
        socket.add([chosenSecurity]);
        await socket.flush();
      } else {
        final secBytes = await _readExact(4, timeout: timeout);
        chosenSecurity = _readUint32(secBytes, 0);
        if (chosenSecurity == 0) {
          final reason = await _readReason(timeout);
          throw VncException('Connection rejected: $reason');
        }
      }

      // 3. Authentication
      if (chosenSecurity == _secVncAuth) {
        _statusController.add('Authenticating (VNC DES)...');
        final challenge = await _readExact(16, timeout: timeout);
        final response = DesCipher.encryptVncChallenge(challenge, password);
        socket.add(response);
        await socket.flush();

        final resultBytes = await _readExact(4, timeout: timeout);
        final result = _readUint32(resultBytes, 0);
        if (result != 0) {
          if (useRfb38) {
            final reason = await _readReason(timeout);
            throw VncException('Authentication failed: $reason');
          }
          throw VncException('Authentication failed (wrong password)');
        }
      } else if (chosenSecurity == _secNone && useRfb38) {
        final resultBytes = await _readExact(4, timeout: timeout);
        final result = _readUint32(resultBytes, 0);
        if (result != 0) {
          final reason = await _readReason(timeout);
          throw VncException('Security handshake failed: $reason');
        }
      }

      // 4. ClientInit & ServerInit
      socket.add([shared ? 1 : 0]);
      await socket.flush();

      final serverInit = await _readExact(24, timeout: timeout);
      _width = _readUint16(serverInit, 0);
      _height = _readUint16(serverInit, 2);
      final nameLength = _readUint32(serverInit, 20);
      final nameBytes =
          nameLength > 0 ? await _readExact(nameLength, timeout: timeout) : Uint8List(0);
      _desktopName = utf8.decode(nameBytes, allowMalformed: true);
      _rgba = Uint8List(_width * _height * 4);

      // 5. Request 32-bit little-endian RGBA pixel format
      _sendSetPixelFormat(socket);
      _sendSetEncodings(socket);
      await socket.flush();

      _connected = true;
      _statusController.add('Connected to $_desktopName (${_width}x$_height)');

      // 6. Kick off framebuffer update loop
      requestFramebufferUpdate(incremental: false);
      unawaited(_readServerMessages());
    } catch (_) {
      await disconnect();
      rethrow;
    }
  }

  void _sendSetPixelFormat(Socket socket) {
    final pkt = Uint8List(20);
    pkt[0] = 0; // SetPixelFormat
    pkt[4] = 32; // bits-per-pixel
    pkt[5] = 24; // depth
    pkt[6] = 0; // big-endian = false
    pkt[7] = 1; // true-colour = true
    _writeUint16(pkt, 8, 255); // red-max
    _writeUint16(pkt, 10, 255); // green-max
    _writeUint16(pkt, 12, 255); // blue-max
    pkt[14] = 0; // red-shift (R at byte 0)
    pkt[15] = 8; // green-shift (G at byte 1)
    pkt[16] = 16; // blue-shift (B at byte 2)
    socket.add(pkt);
  }

  void _sendSetEncodings(Socket socket) {
    const encodings = [_encRaw, _encDesktopSize];
    final pkt = Uint8List(4 + encodings.length * 4);
    pkt[0] = 2; // SetEncodings
    _writeUint16(pkt, 2, encodings.length);
    for (var i = 0; i < encodings.length; i++) {
      _writeInt32(pkt, 4 + i * 4, encodings[i]);
    }
    socket.add(pkt);
  }

  /// Requests a full or incremental framebuffer update from the server.
  void requestFramebufferUpdate({bool incremental = true}) {
    final socket = _socket;
    if (!_connected || socket == null) return;
    final pkt = Uint8List(10);
    pkt[0] = 3; // FramebufferUpdateRequest
    pkt[1] = incremental ? 1 : 0;
    _writeUint16(pkt, 2, 0);
    _writeUint16(pkt, 4, 0);
    _writeUint16(pkt, 6, _width);
    _writeUint16(pkt, 8, _height);
    socket.add(pkt);
  }

  /// Sends a mouse pointer event (`buttonMask`: bit0=left, bit1=middle, bit2=right).
  void sendPointerEvent(int x, int y, {int buttonMask = 0}) {
    final socket = _socket;
    if (!_connected || socket == null) return;
    final cx = x.clamp(0, _width > 0 ? _width - 1 : 0);
    final cy = y.clamp(0, _height > 0 ? _height - 1 : 0);
    final pkt = Uint8List(6);
    pkt[0] = 5; // PointerEvent
    pkt[1] = buttonMask & 0xFF;
    _writeUint16(pkt, 2, cx);
    _writeUint16(pkt, 4, cy);
    socket.add(pkt);
  }

  /// Sends an X11 keysym press/release event.
  void sendKeyEvent(int keysym, {required bool down}) {
    final socket = _socket;
    if (!_connected || socket == null) return;
    final pkt = Uint8List(8);
    pkt[0] = 4; // KeyEvent
    pkt[1] = down ? 1 : 0;
    _writeUint32(pkt, 4, keysym);
    socket.add(pkt);
  }

  /// Convenience helper to tap a single keysym down and up.
  void sendKeyTap(int keysym) {
    sendKeyEvent(keysym, down: true);
    sendKeyEvent(keysym, down: false);
  }

  /// Sends Ctrl+Alt+Delete to the remote desktop.
  void sendCtrlAltDel() {
    sendKeyEvent(keyControlL, down: true);
    sendKeyEvent(keyAltL, down: true);
    sendKeyEvent(keyDelete, down: true);
    sendKeyEvent(keyDelete, down: false);
    sendKeyEvent(keyAltL, down: false);
    sendKeyEvent(keyControlL, down: false);
  }

  /// Types an ASCII string via sequential key events.
  void sendText(String text) {
    for (final code in text.codeUnits) {
      if (code == 10 || code == 13) {
        sendKeyTap(keyReturn);
      } else if (code == 9) {
        sendKeyTap(keyTab);
      } else if (code == 8) {
        sendKeyTap(keyBackSpace);
      } else if (code >= 0x20 && code <= 0x7E) {
        sendKeyTap(code);
      }
    }
  }

  Future<void> _readServerMessages() async {
    try {
      while (_connected && !_closing) {
        final typeBytes = await _readExact(1);
        final msgType = typeBytes[0];
        switch (msgType) {
          case 0: // FramebufferUpdate
            await _handleFramebufferUpdate();
            break;
          case 1: // SetColourMapEntries
            final hdr = await _readExact(5);
            final count = _readUint16(hdr, 3);
            await _readExact(count * 6);
            break;
          case 2: // Bell
            break;
          case 3: // ServerCutText
            final hdr = await _readExact(7);
            final len = _readUint32(hdr, 3);
            if (len > 0) await _readExact(len);
            break;
          default:
            break;
        }
      }
    } catch (e) {
      if (!_closing) {
        _statusController.add('Stream ended: $e');
      }
    }
  }

  Future<void> _handleFramebufferUpdate() async {
    final hdr = await _readExact(3); // padding(1) + numRects(2)
    final numRects = _readUint16(hdr, 1);

    var updated = false;
    for (var i = 0; i < numRects; i++) {
      final rectHdr = await _readExact(12);
      final x = _readUint16(rectHdr, 0);
      final y = _readUint16(rectHdr, 2);
      final w = _readUint16(rectHdr, 4);
      final h = _readUint16(rectHdr, 6);
      final encoding = _readInt32(rectHdr, 8);

      if (encoding == _encDesktopSize) {
        _width = w;
        _height = h;
        _rgba = Uint8List(_width * _height * 4);
        updated = true;
      } else if (encoding == _encRaw) {
        final byteCount = w * h * 4;
        final rawPixels = await _readExact(byteCount);
        for (var row = 0; row < h; row++) {
          final dy = y + row;
          if (dy >= _height) break;
          final srcStart = row * w * 4;
          final dstStart = (dy * _width + x) * 4;
          final copyWidth = (x + w <= _width ? w : _width - x);
          if (copyWidth <= 0) continue;
          final copyBytes = copyWidth * 4;
          _rgba.setRange(dstStart, dstStart + copyBytes, rawPixels, srcStart);
          // Ensure opaque alpha channel.
          for (var p = dstStart + 3; p < dstStart + copyBytes; p += 4) {
            _rgba[p] = 255;
          }
        }
        updated = true;
      } else {
        throw VncException('Unsupported VNC rectangle encoding: $encoding');
      }
    }

    if (updated && !_frameController.isClosed) {
      _frameController.add(
        VncFrame(
          width: _width,
          height: _height,
          rgbaPixels: Uint8List.fromList(_rgba),
          updatedAt: DateTime.now(),
        ),
      );
    }
    requestFramebufferUpdate(incremental: true);
  }

  Future<String> _readReason(Duration timeout) async {
    final lenBytes = await _readExact(4, timeout: timeout);
    final len = _readUint32(lenBytes, 0);
    if (len == 0) return 'Unknown error';
    final msgBytes = await _readExact(len, timeout: timeout);
    return utf8.decode(msgBytes, allowMalformed: true);
  }

  void _onData(Uint8List chunk) {
    _buffer.add(chunk);
    _resolveWaiters();
  }

  void _resolveWaiters() {
    while (_waiters.isNotEmpty) {
      final first = _waiters.first;
      if (_buffer.length < first.length) break;
      final all = _buffer.takeBytes();
      final slice = Uint8List.fromList(all.sublist(0, first.length));
      if (all.length > first.length) {
        _buffer.add(all.sublist(first.length));
      }
      _waiters.removeAt(0);
      if (!first.completer.isCompleted) {
        first.completer.complete(slice);
      }
    }
  }

  void _failWaiters(Object error) {
    while (_waiters.isNotEmpty) {
      final w = _waiters.removeAt(0);
      if (!w.completer.isCompleted) {
        w.completer.completeError(error);
      }
    }
  }

  Future<Uint8List> _readExact(int length, {Duration? timeout}) {
    if (_buffer.length >= length) {
      final all = _buffer.takeBytes();
      final slice = Uint8List.fromList(all.sublist(0, length));
      if (all.length > length) {
        _buffer.add(all.sublist(length));
      }
      return Future.value(slice);
    }
    final completer = Completer<Uint8List>();
    _waiters.add(_ByteWaiter(length, completer));
    if (timeout != null) {
      return completer.future.timeout(
        timeout,
        onTimeout: () {
          _waiters.removeWhere((w) => identical(w.completer, completer));
          throw VncException('Timed out waiting for server response');
        },
      );
    }
    return completer.future;
  }

  Future<void> disconnect() async {
    _closing = true;
    _connected = false;
    _failWaiters(VncException('Disconnected'));
    await _subscription?.cancel();
    _subscription = null;
    await _socket?.close();
    _socket?.destroy();
    _socket = null;
    _buffer.clear();
  }

  Future<void> dispose() async {
    await disconnect();
    await _frameController.close();
    await _statusController.close();
  }

  static int _readUint16(Uint8List data, int offset) =>
      (data[offset] << 8) | data[offset + 1];

  static int _readUint32(Uint8List data, int offset) =>
      (data[offset] << 24) |
      (data[offset + 1] << 16) |
      (data[offset + 2] << 8) |
      data[offset + 3];

  static int _readInt32(Uint8List data, int offset) {
    final u = _readUint32(data, offset);
    return u >= 0x80000000 ? u - 0x100000000 : u;
  }

  static void _writeUint16(Uint8List data, int offset, int value) {
    data[offset] = (value >> 8) & 0xFF;
    data[offset + 1] = value & 0xFF;
  }

  static void _writeUint32(Uint8List data, int offset, int value) {
    data[offset] = (value >> 24) & 0xFF;
    data[offset + 1] = (value >> 16) & 0xFF;
    data[offset + 2] = (value >> 8) & 0xFF;
    data[offset + 3] = value & 0xFF;
  }

  static void _writeInt32(Uint8List data, int offset, int value) {
    _writeUint32(data, offset, value & 0xFFFFFFFF);
  }
}

class _ByteWaiter {
  _ByteWaiter(this.length, this.completer);
  final int length;
  final Completer<Uint8List> completer;
}
