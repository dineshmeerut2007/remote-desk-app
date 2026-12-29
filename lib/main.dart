import 'dart:async';

import 'package:flutter/material.dart';

import 'models/connection_profile.dart';
import 'screens/connect_screen.dart';
import 'screens/saved_screen.dart';
import 'screens/session_screen.dart';
import 'services/credential_store.dart';
import 'services/rdp_service.dart';
import 'services/vnc_client.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const RemoteDeskApp());
}

class RemoteDeskApp extends StatelessWidget {
  const RemoteDeskApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF2563EB);
    return MaterialApp(
      title: 'RemoteDesk',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: seed,
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: seed,
        brightness: Brightness.dark,
      ),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final CredentialStore _store = CredentialStore();
  final RdpService _rdpService = RdpService();
  final VncClient _vncClient = VncClient();
  StreamSubscription<String>? _statusSub;

  int _tabIndex = 0;
  List<ConnectionProfile> _profiles = [];
  ConnectionProfile? _editingProfile;
  String _editingPassword = '';
  ConnectionProfile? _activeProfile;
  String _activePassword = '';
  RdpProbeResult? _rdpProbe;
  bool _isConnecting = false;
  String _statusMessage = 'Ready';

  @override
  void initState() {
    super.initState();
    _statusSub = _vncClient.status.listen((msg) {
      if (mounted) setState(() => _statusMessage = msg);
    });
    _loadSaved();
  }

  Future<void> _loadSaved() async {
    final loaded = await _store.loadProfiles();
    if (mounted) setState(() => _profiles = loaded);
  }

  @override
  void dispose() {
    _statusSub?.cancel();
    _vncClient.dispose();
    super.dispose();
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _saveProfile(ConnectionProfile profile, String password) async {
    await _store.saveProfile(profile, password: password);
    await _loadSaved();
  }

  Future<void> _connect(ConnectionProfile profile, String password) async {
    setState(() {
      _isConnecting = true;
      _statusMessage = 'Connecting to ${profile.endpoint}...';
    });

    await _saveProfile(profile, password);

    if (profile.protocol == RemoteProtocol.rdp) {
      final probe = await RdpService.probeConnection(
        host: profile.host,
        port: profile.port,
      );
      if (!mounted) return;
      setState(() {
        _isConnecting = false;
        _activeProfile = profile;
        _activePassword = password;
        _rdpProbe = probe;
        _statusMessage = probe.message;
        _tabIndex = 2;
      });
      _showSnack(probe.message);
      return;
    }

    // VNC (RFB 3.3 / 3.8) live TCP session
    try {
      await _vncClient.connect(
        host: profile.host,
        port: profile.port,
        password: password,
      );
      if (!mounted) return;
      setState(() {
        _isConnecting = false;
        _activeProfile = profile;
        _activePassword = password;
        _rdpProbe = null;
        _tabIndex = 2;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isConnecting = false;
        _statusMessage = 'Connection failed: $e';
      });
      _showSnack('VNC connect नहीं हो सका: $e');
    }
  }

  Future<void> _disconnect() async {
    await _vncClient.disconnect();
    if (!mounted) return;
    setState(() {
      _activeProfile = null;
      _activePassword = '';
      _rdpProbe = null;
      _statusMessage = 'Disconnected';
      _tabIndex = 0;
    });
  }

  Future<void> _connectSaved(ConnectionProfile profile) async {
    final pwd = await _store.loadPassword(profile.id) ?? '';
    await _connect(profile, pwd);
  }

  Future<void> _editSaved(ConnectionProfile profile) async {
    final pwd = await _store.loadPassword(profile.id) ?? '';
    setState(() {
      _editingProfile = profile;
      _editingPassword = pwd;
      _tabIndex = 0;
    });
  }

  Future<void> _deleteSaved(ConnectionProfile profile) async {
    await _store.deleteProfile(profile.id);
    await _loadSaved();
    _showSnack('Profile deleted');
  }

  Future<void> _openExternalRdp(ConnectionProfile profile) async {
    final ok = await _rdpService.launchExternalUri(profile);
    if (!ok) {
      _showSnack('rdp:// launcher ऐप नहीं मिला — .rdp file share करें');
    }
  }

  Future<void> _shareRdpFile(ConnectionProfile profile) async {
    final ok = await _rdpService.shareRdpFile(profile);
    if (!ok) {
      _showSnack('.rdp share केवल Android / iOS डिवाइस पर उपलब्ध है');
    }
  }

  Future<void> _tryNativeFreeRdp(ConnectionProfile profile) async {
    final ok = await _rdpService.launchNativeFreeRdp(
      profile: profile,
      password: _activePassword,
    );
    if (!ok) {
      _showSnack(
        'Native FreeRDP SDK linked नहीं है — .rdp file या rdp:// app से खोलें',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      ConnectScreen(
        initialProfile: _editingProfile,
        initialPassword: _editingPassword,
        isConnecting: _isConnecting,
        onConnect: _connect,
        onSaveOnly: _saveProfile,
        onShareRdp: _shareRdpFile,
      ),
      SavedScreen(
        profiles: _profiles,
        onConnect: _connectSaved,
        onEdit: _editSaved,
        onDelete: _deleteSaved,
      ),
      SessionScreen(
        activeProfile: _activeProfile,
        vncClient: _vncClient,
        rdpProbe: _rdpProbe,
        statusMessage: _statusMessage,
        onDisconnect: _disconnect,
        onOpenExternalRdp: _openExternalRdp,
        onShareRdpFile: _shareRdpFile,
        onTryNativeFreeRdp: _tryNativeFreeRdp,
      ),
    ];

    final titles = ['RemoteDesk', 'Saved Connections', 'Remote Session'];

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Icon(Icons.desktop_windows_rounded, size: 22),
            const SizedBox(width: 8),
            Text(titles[_tabIndex]),
          ],
        ),
        actions: [
          if (_activeProfile != null && _tabIndex != 2)
            IconButton(
              tooltip: 'Active session',
              onPressed: () => setState(() => _tabIndex = 2),
              icon: const Icon(Icons.circle, size: 12, color: Colors.green),
            ),
        ],
      ),
      body: IndexedStack(index: _tabIndex, children: screens),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.add_link_rounded),
            label: 'Connect',
          ),
          NavigationDestination(
            icon: Icon(Icons.bookmarks_outlined),
            selectedIcon: Icon(Icons.bookmarks_rounded),
            label: 'Saved',
          ),
          NavigationDestination(
            icon: Icon(Icons.monitor_outlined),
            selectedIcon: Icon(Icons.monitor_rounded),
            label: 'Session',
          ),
        ],
      ),
    );
  }
}
