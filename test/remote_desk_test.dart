import 'package:flutter_test/flutter_test.dart';
import 'package:remote_desk_app/main.dart';
import 'package:remote_desk_app/models/connection_profile.dart';
import 'package:remote_desk_app/services/rdp_protocol.dart';
import 'package:remote_desk_app/services/validators.dart';

void main() {
  test('validates IPv4, IPv6, hostname, and ports', () {
    expect(ConnectionValidators.isValidIpv4('192.168.1.10'), isTrue);
    expect(ConnectionValidators.isValidIpv4('256.0.0.1'), isFalse);
    expect(ConnectionValidators.isValidIpv6('fe80::1'), isTrue);
    expect(ConnectionValidators.validatePort('3389'), isNull);
    expect(ConnectionValidators.validatePort('5900'), isNull);
    expect(ConnectionValidators.validatePort('99999'), isNotNull);
  });

  test('generates standard .rdp file without storing password', () {
    final profile = ConnectionProfile(
      id: '1',
      name: 'Work PC',
      protocol: RemoteProtocol.rdp,
      addressMode: AddressMode.ipv4,
      host: '192.168.1.45',
      port: 3389,
      username: 'administrator',
      domain: 'CORP',
    );
    final rdp = RdpProtocol.generateRdpFile(profile);
    expect(rdp, contains('full address:s:192.168.1.45:3389'));
    expect(rdp, contains('username:s:CORP\\administrator'));
    expect(profile.toJson().containsKey('password'), isFalse);
  });

  testWidgets('renders RemoteDesk navigation shell and protocol switch', (tester) async {
    await tester.pumpWidget(const RemoteDeskApp());
    expect(find.text('RemoteDesk'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
    expect(find.text('Saved'), findsOneWidget);
    expect(find.text('Session'), findsOneWidget);
    expect(find.text('RDP (:3389)'), findsOneWidget);
    expect(find.text('VNC (:5900)'), findsOneWidget);
  });
}
