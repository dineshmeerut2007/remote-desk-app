import 'dart:convert';
import 'dart:typed_data';

/// Pure-Dart FIPS 46-3 DES block cipher used for VNC (RFB) Security Type 2
/// challenge-response authentication.
///
/// RFB reverses the bit order within every byte of the 8-byte DES key before
/// generating round subkeys. Use [encryptVncChallenge] for VNC authentication
/// and [encryptBlock] for standard DES encryption.
class DesCipher {
  static const List<int> _ip = [
    58, 50, 42, 34, 26, 18, 10, 2,
    60, 52, 44, 36, 28, 20, 12, 4,
    62, 54, 46, 38, 30, 22, 14, 6,
    64, 56, 48, 40, 32, 24, 16, 8,
    57, 49, 41, 33, 25, 17, 9, 1,
    59, 51, 43, 35, 27, 19, 11, 3,
    61, 53, 45, 37, 29, 21, 13, 5,
    63, 55, 47, 39, 31, 23, 15, 7,
  ];

  static const List<int> _fp = [
    40, 8, 48, 16, 56, 24, 64, 32,
    39, 7, 47, 15, 55, 23, 63, 31,
    38, 6, 46, 14, 54, 22, 62, 30,
    37, 5, 45, 13, 53, 21, 61, 29,
    36, 4, 44, 12, 52, 20, 60, 28,
    35, 3, 43, 11, 51, 19, 59, 27,
    34, 2, 42, 10, 50, 18, 58, 26,
    33, 1, 41, 9, 49, 17, 57, 25,
  ];

  static const List<int> _e = [
    32, 1, 2, 3, 4, 5,
    4, 5, 6, 7, 8, 9,
    8, 9, 10, 11, 12, 13,
    12, 13, 14, 15, 16, 17,
    16, 17, 18, 19, 20, 21,
    20, 21, 22, 23, 24, 25,
    24, 25, 26, 27, 28, 29,
    28, 29, 30, 31, 32, 1,
  ];

  static const List<int> _p = [
    16, 7, 20, 21, 29, 12, 28, 17,
    1, 15, 23, 26, 5, 18, 31, 10,
    2, 8, 24, 14, 32, 27, 3, 9,
    19, 13, 30, 6, 22, 11, 4, 25,
  ];

  static const List<int> _pc1 = [
    57, 49, 41, 33, 25, 17, 9,
    1, 58, 50, 42, 34, 26, 18,
    10, 2, 59, 51, 43, 35, 27,
    19, 11, 3, 60, 52, 44, 36,
    63, 55, 47, 39, 31, 23, 15,
    7, 62, 54, 46, 38, 30, 22,
    14, 6, 61, 53, 45, 37, 29,
    21, 13, 5, 28, 20, 12, 4,
  ];

  static const List<int> _pc2 = [
    14, 17, 11, 24, 1, 5,
    3, 28, 15, 6, 21, 10,
    23, 19, 12, 4, 26, 8,
    16, 7, 27, 20, 13, 2,
    41, 52, 31, 37, 47, 55,
    30, 40, 51, 45, 33, 48,
    44, 49, 39, 56, 34, 53,
    46, 42, 50, 36, 29, 32,
  ];

  static const List<int> _shifts = [
    1, 1, 2, 2, 2, 2, 2, 2,
    1, 2, 2, 2, 2, 2, 2, 1,
  ];

  static const List<List<int>> _sBoxes = [
    [
      14, 4, 13, 1, 2, 15, 11, 8, 3, 10, 6, 12, 5, 9, 0, 7,
      0, 15, 7, 4, 14, 2, 13, 1, 10, 6, 12, 11, 9, 5, 3, 8,
      4, 1, 14, 8, 13, 6, 2, 11, 15, 12, 9, 7, 3, 10, 5, 0,
      15, 12, 8, 2, 4, 9, 1, 7, 5, 11, 3, 14, 10, 0, 6, 13,
    ],
    [
      15, 1, 8, 14, 6, 11, 3, 4, 9, 7, 2, 13, 12, 0, 5, 10,
      3, 13, 4, 7, 15, 2, 8, 14, 12, 0, 1, 10, 6, 9, 11, 5,
      0, 14, 7, 11, 10, 4, 13, 1, 5, 8, 12, 6, 9, 3, 2, 15,
      13, 8, 10, 1, 3, 15, 4, 2, 11, 6, 7, 12, 0, 5, 14, 9,
    ],
    [
      10, 0, 9, 14, 6, 3, 15, 5, 1, 13, 12, 7, 11, 4, 2, 8,
      13, 7, 0, 9, 3, 4, 6, 10, 2, 8, 5, 14, 12, 11, 15, 1,
      13, 6, 4, 9, 8, 15, 3, 0, 11, 1, 2, 12, 5, 10, 14, 7,
      1, 10, 13, 0, 6, 9, 8, 7, 4, 15, 14, 3, 11, 5, 2, 12,
    ],
    [
      7, 13, 14, 3, 0, 6, 9, 10, 1, 2, 8, 5, 11, 12, 4, 15,
      13, 8, 11, 5, 6, 15, 0, 3, 4, 7, 2, 12, 1, 10, 14, 9,
      10, 6, 9, 0, 12, 11, 7, 13, 15, 1, 3, 14, 5, 2, 8, 4,
      3, 15, 0, 6, 10, 1, 13, 8, 9, 4, 5, 11, 12, 7, 2, 14,
    ],
    [
      2, 12, 4, 1, 7, 10, 11, 6, 8, 5, 3, 15, 13, 0, 14, 9,
      14, 11, 2, 12, 4, 7, 13, 1, 5, 0, 15, 10, 3, 9, 8, 6,
      4, 2, 1, 11, 10, 13, 7, 8, 15, 9, 12, 5, 6, 3, 0, 14,
      11, 8, 12, 7, 1, 14, 2, 13, 6, 15, 0, 9, 10, 4, 5, 3,
    ],
    [
      12, 1, 10, 15, 9, 2, 6, 8, 0, 13, 3, 4, 14, 7, 5, 11,
      10, 15, 4, 2, 7, 12, 9, 5, 6, 1, 13, 14, 0, 11, 3, 8,
      9, 14, 15, 5, 2, 8, 12, 3, 7, 0, 4, 10, 1, 13, 11, 6,
      4, 3, 2, 12, 9, 5, 15, 10, 11, 14, 1, 7, 6, 0, 8, 13,
    ],
    [
      4, 11, 2, 14, 15, 0, 8, 13, 3, 12, 9, 7, 5, 10, 6, 1,
      13, 0, 11, 7, 4, 9, 1, 10, 14, 3, 5, 12, 2, 15, 8, 6,
      1, 4, 11, 13, 12, 3, 7, 14, 10, 15, 6, 8, 0, 5, 9, 2,
      6, 11, 13, 8, 1, 4, 10, 7, 9, 5, 0, 15, 14, 2, 3, 12,
    ],
    [
      13, 2, 8, 4, 6, 15, 11, 1, 10, 9, 3, 14, 5, 0, 12, 7,
      1, 15, 13, 8, 10, 3, 7, 4, 12, 5, 6, 11, 0, 14, 9, 2,
      7, 11, 4, 1, 9, 12, 14, 2, 0, 6, 10, 13, 15, 3, 5, 8,
      2, 1, 14, 7, 4, 10, 8, 13, 15, 12, 9, 0, 3, 5, 6, 11,
    ],
  ];

  static int _permute(int value, int inBits, List<int> table) {
    var out = 0;
    for (final pos in table) {
      final bit = (value >> (inBits - pos)) & 1;
      out = (out << 1) | bit;
    }
    return out;
  }

  static int _bytesToInt64(Uint8List bytes, [int offset = 0]) {
    var result = 0;
    for (var i = 0; i < 8; i++) {
      result = (result << 8) | bytes[offset + i];
    }
    return result;
  }

  static Uint8List _int64ToBytes(int value) {
    final out = Uint8List(8);
    for (var i = 7; i >= 0; i--) {
      out[i] = value & 0xFF;
      value = value >>> 8;
    }
    return out;
  }

  static int _reverseByteBits(int b) {
    var r = 0;
    for (var i = 0; i < 8; i++) {
      r = (r << 1) | ((b >> i) & 1);
    }
    return r & 0xFF;
  }

  static List<int> _generateSubkeys(Uint8List key) {
    if (key.length != 8) {
      throw ArgumentError.value(key.length, 'key', 'DES key must be 8 bytes');
    }
    final key64 = _bytesToInt64(key);
    final pc1 = _permute(key64, 64, _pc1);
    var c = (pc1 >>> 28) & 0x0FFFFFFF;
    var d = pc1 & 0x0FFFFFFF;

    final subkeys = List<int>.filled(16, 0);
    for (var i = 0; i < 16; i++) {
      final s = _shifts[i];
      c = ((c << s) | (c >>> (28 - s))) & 0x0FFFFFFF;
      d = ((d << s) | (d >>> (28 - s))) & 0x0FFFFFFF;
      final cd = (c << 28) | d;
      subkeys[i] = _permute(cd, 56, _pc2);
    }
    return subkeys;
  }

  /// Encrypts a single 8-byte block with a standard 8-byte DES [key].
  static Uint8List encryptBlock(Uint8List block, Uint8List key) {
    if (block.length != 8) {
      throw ArgumentError.value(block.length, 'block', 'DES block must be 8 bytes');
    }
    final subkeys = _generateSubkeys(key);
    final ip = _permute(_bytesToInt64(block), 64, _ip);
    var l = (ip >>> 32) & 0xFFFFFFFF;
    var r = ip & 0xFFFFFFFF;

    for (var round = 0; round < 16; round++) {
      final expanded = _permute(r, 32, _e);
      final xored = expanded ^ subkeys[round];
      var sOut = 0;
      for (var box = 0; box < 8; box++) {
        final chunk = (xored >>> (42 - box * 6)) & 0x3F;
        final row = ((chunk & 0x20) >>> 4) | (chunk & 0x01);
        final col = (chunk >>> 1) & 0x0F;
        sOut = (sOut << 4) | _sBoxes[box][row * 16 + col];
      }
      final f = _permute(sOut, 32, _p);
      final nextR = (l ^ f) & 0xFFFFFFFF;
      l = r;
      r = nextR;
    }

    final preOutput = (r << 32) | l;
    final fp = _permute(preOutput, 64, _fp);
    return _int64ToBytes(fp);
  }

  /// Derives the 8-byte bit-reversed key required by VNC RFB authentication.
  static Uint8List deriveVncKey(String password) {
    final encoded = utf8.encode(password);
    final key = Uint8List(8);
    for (var i = 0; i < 8; i++) {
      final rawByte = i < encoded.length ? encoded[i] : 0;
      key[i] = _reverseByteBits(rawByte);
    }
    return key;
  }

  /// Encrypts a 16-byte VNC server challenge using [password] (RFB 3.3/3.8).
  static Uint8List encryptVncChallenge(Uint8List challenge, String password) {
    if (challenge.length != 16) {
      throw ArgumentError.value(
        challenge.length,
        'challenge',
        'VNC challenge must be 16 bytes',
      );
    }
    final key = deriveVncKey(password);
    final first = encryptBlock(Uint8List.sublistView(challenge, 0, 8), key);
    final second = encryptBlock(Uint8List.sublistView(challenge, 8, 16), key);
    final result = Uint8List(16);
    result.setRange(0, 8, first);
    result.setRange(8, 16, second);
    return result;
  }
}
