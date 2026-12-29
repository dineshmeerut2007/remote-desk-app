import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../lib/models/connection_profile.dart';
import '../lib/services/des_cipher.dart';
import '../lib/services/rdp_protocol.dart';
import '../lib/services/validators.dart';
import '../lib/services/vnc_client.dart';

int _passed = 0;
int _failed = 0;

void expect(bool condition, String label) {
  if (condition) {
    _passed++;
    stdout.writeln('  PASS: $label');
  } else {
    _failed++;
    stderr.writeln('  FAIL: $label');
  }
}

Uint8List _hexToBytes(String hex) {
  final clean = hex.replaceAll(' ', '');
  final out = Uint8List(clean.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

String _bytesToHex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Future<void> main() async {
  stdout.writeln('=== 1. Validators & Profile Serialization ===');
  expect(ConnectionValidators.isValidIpv4('192.168.1.45'), 'Valid IPv4');
  expect(!ConnectionValidators.isValidIpv4('999.168.1.1'), 'Reject invalid IPv4');
  expect(ConnectionValidators.isValidIpv6('fe80::1'), 'Valid compressed IPv6');
  expect(ConnectionValidators.isValidIpv6('2001:0db8:85a3:0000:0000:8a2e:0370:7334'), 'Valid full IPv6');
  expect(ConnectionValidators.isValidIpv6('::ffff:192.0.2.128'), 'Valid IPv4-mapped IPv6');
  expect(!ConnectionValidators.isValidIpv6('fe80:::1'), 'Reject invalid triple-colon IPv6');
  expect(ConnectionValidators.isValidHostname('desktop.office.local'), 'Valid hostname');
  expect(ConnectionValidators.validatePort('3389') == null, 'Valid port 3389');
  expect(ConnectionValidators.validatePort('0') != null, 'Reject port 0');
  expect(ConnectionValidators.validatePort('70000') != null, 'Reject port > 65535');
  expect(
    ConnectionValidators.validateUsername('', RemoteProtocol.rdp) != null,
    'RDP requires username',
  );
  expect(
    ConnectionValidators.validateUsername('', RemoteProtocol.vnc) == null,
    'VNC allows empty username',
  );

  final profile = ConnectionProfile(
    id: 'p1',
    name: 'Office PC',
    protocol: RemoteProtocol.rdp,
    addressMode: AddressMode.ipv6,
    host: 'fe80::1',
    port: 3390,
    username: 'admin',
    domain: 'CORP',
  );
  expect(profile.endpoint == '[fe80::1]:3390', 'IPv6 endpoint brackets');
  expect(profile.qualifiedUsername == 'CORP\\admin', 'Qualified RDP username');
  expect(
    !profile.toJson().containsKey('password'),
    'Profile JSON never stores plaintext password',
  );
  expect(
    ConnectionValidators.buildLaunchUri(profile) == 'rdp://CORP%5Cadmin@[fe80::1]:3390',
    'RDP URI formatting',
  );

  stdout.writeln('\n=== 2. DES Cipher & VNC Challenge-Response ===');
  // Official FIPS PUB 46-3 / textbook DES vector
  final key = _hexToBytes('133457799BBCDFF1');
  final plain = _hexToBytes('0123456789ABCDEF');
  final encrypted = DesCipher.encryptBlock(plain, key);
  expect(
    _bytesToHex(encrypted) == '85e813540f0ab405',
    'DES NIST test vector matches 85e813540f0ab405',
  );
  final challenge = _hexToBytes('00112233445566778899AABBCCDDEEFF');
  final vncResp = DesCipher.encryptVncChallenge(challenge, 'secret12');
  expect(vncResp.length == 16, 'VNC DES response is 16 bytes');

  stdout.writeln('\n=== 3. RDP X.224 Handshake Probe (Loopback TCP) ===');
  final rdpServer = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  rdpServer.listen((client) async {
    final req = await client.first;
    expect(req.length == 19 && req[0] == 0x03 && req[5] == 0xE0, 'Server received valid RDP_NEG_REQ');
    // Respond with TPKT + X.224 Confirm + RDP_NEG_RSP (PROTOCOL_HYBRID = 0x02)
    client.add([
      0x03, 0x00, 0x00, 0x13,
      0x0E, 0xD0, 0x00, 0x00, 0x12, 0x34, 0x00,
      0x02, 0x00, 0x08, 0x00, 0x02, 0x00, 0x00, 0x00,
    ]);
    await client.flush();
    await client.close();
  });
  final probe = await RdpProtocol.probeConnection(
    host: '127.0.0.1',
    port: rdpServer.port,
  );
  expect(probe.reachable, 'RDP probe reports server reachable');
  expect(probe.securityProtocol.contains('CredSSP'), 'RDP probe detects CredSSP / NLA');
  final rdpFile = RdpProtocol.generateRdpFile(profile);
  expect(rdpFile.contains('full address:s:[fe80::1]:3390'), '.rdp file contains full address');
  expect(rdpFile.contains('username:s:CORP\\admin'), '.rdp file contains domain\\username');
  await rdpServer.close();

  stdout.writeln('\n=== 4. VNC (RFB 3.8) Client Full Handshake + Frame (Loopback TCP) ===');
  final vncServer = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final vncCompleter = Completer<void>();
  const mockPassword = 'testpass';
  final mockChallenge = _hexToBytes('102030405060708090A0B0C0D0E0F001');
  final expectedAuth = DesCipher.encryptVncChallenge(mockChallenge, mockPassword);

  vncServer.listen((client) async {
    final buf = BytesBuilder();
    final it = StreamIterator<Uint8List>(client);
    Future<Uint8List> readN(int n) async {
      while (buf.length < n) {
        if (!await it.moveNext()) throw StateError('Unexpected EOF');
        buf.add(it.current);
      }
      final all = buf.takeBytes();
      final slice = Uint8List.fromList(all.sublist(0, n));
      if (all.length > n) buf.add(all.sublist(n));
      return slice;
    }

    // 1. Send RFB 3.8 banner
    client.add(ascii.encode('RFB 003.008\n'));
    final cliVer = ascii.decode(await readN(12));
    expect(cliVer == 'RFB 003.008\n', 'VNC server received RFB 003.008');

    // 2. Offer VNC Auth (2)
    client.add([1, 2]);
    final chosen = await readN(1);
    expect(chosen[0] == 2, 'VNC client selected VNC Auth (type 2)');

    // 3. Challenge/response
    client.add(mockChallenge);
    final clientResp = await readN(16);
    expect(_bytesToHex(clientResp) == _bytesToHex(expectedAuth), 'VNC DES auth response matched');
    client.add([0, 0, 0, 0]); // SecurityResult OK

    // 4. ClientInit & ServerInit (2x2 desktop named "MockPC")
    await readN(1);
    final nameBytes = utf8.encode('MockPC');
    final init = ByteData(24);
    init.setUint16(0, 2); // width
    init.setUint16(2, 2); // height
    init.setUint32(20, nameBytes.length);
    client.add(init.buffer.asUint8List());
    client.add(nameBytes);

    // 5. Read SetPixelFormat(20) + SetEncodings(12) + FramebufferUpdateRequest(10)
    await readN(20);
    await readN(12);
    await readN(10);

    // 6. Send FramebufferUpdate with 1 Raw 2x2 rectangle (16 bytes RGBA)
    final fb = BytesBuilder();
    fb.add([0, 0, 0, 1]); // msgType=0, pad=0, numRects=1
    final rect = ByteData(12);
    rect.setUint16(0, 0);
    rect.setUint16(2, 0);
    rect.setUint16(4, 2);
    rect.setUint16(6, 2);
    rect.setInt32(8, 0); // Raw
    fb.add(rect.buffer.asUint8List());
    fb.add(Uint8List.fromList([
      255, 0, 0, 255,
      0, 255, 0, 255,
      0, 0, 255, 255,
      255, 255, 255, 255,
    ]));
    client.add(fb.takeBytes());

    // Read next incremental request + PointerEvent(6) + KeyEvent(8)
    await readN(10);
    final ptr = await readN(6);
    expect(ptr[0] == 5 && ptr[1] == 1, 'VNC server received PointerEvent left-click');
    final keyEvt = await readN(8);
    expect(keyEvt[0] == 4 && keyEvt[1] == 1, 'VNC server received KeyEvent press');

    vncCompleter.complete();
    await it.cancel();
    await client.close();
  });

  final vnc = VncClient();
  final frameFuture = vnc.frames.first;
  await vnc.connect(
    host: '127.0.0.1',
    port: vncServer.port,
    password: mockPassword,
  );
  expect(vnc.isConnected, 'VncClient connected successfully');
  expect(vnc.desktopName == 'MockPC' && vnc.width == 2 && vnc.height == 2, 'VncClient parsed ServerInit');

  final frame = await frameFuture.timeout(const Duration(seconds: 5));
  expect(frame.width == 2 && frame.height == 2 && frame.rgbaPixels.length == 16, 'VncClient decoded 2x2 RGBA frame');
  expect(frame.rgbaPixels[0] == 255 && frame.rgbaPixels[5] == 255 && frame.rgbaPixels[10] == 255, 'VncClient pixel RGB values exact');

  vnc.sendPointerEvent(1, 1, buttonMask: 1);
  vnc.sendKeyEvent(VncClient.keyReturn, down: true);
  await vncCompleter.future.timeout(const Duration(seconds: 5));
  await vnc.dispose();
  await vncServer.close();

  stdout.writeln('\nSummary: $_passed passed, $_failed failed');
  exit(_failed > 0 ? 1 : 0);
}
