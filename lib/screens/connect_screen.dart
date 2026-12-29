import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/connection_profile.dart';
import '../services/rdp_service.dart';
import '../services/validators.dart';

class ConnectScreen extends StatefulWidget {
  const ConnectScreen({
    super.key,
    required this.initialProfile,
    required this.initialPassword,
    required this.isConnecting,
    required this.onConnect,
    required this.onSaveOnly,
    required this.onShareRdp,
  });

  final ConnectionProfile? initialProfile;
  final String initialPassword;
  final bool isConnecting;
  final Future<void> Function(ConnectionProfile profile, String password)
      onConnect;
  final Future<void> Function(ConnectionProfile profile, String password)
      onSaveOnly;
  final Future<void> Function(ConnectionProfile profile) onShareRdp;

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _hostCtrl = TextEditingController();
  final _portCtrl = TextEditingController(text: '3389');
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _domainCtrl = TextEditingController();

  RemoteProtocol _protocol = RemoteProtocol.rdp;
  AddressMode _addressMode = AddressMode.ipv4;
  bool _obscurePassword = true;
  bool _savePassword = true;
  bool _useTls = true;
  String? _editingId;

  @override
  void initState() {
    super.initState();
    _applyProfile(widget.initialProfile, widget.initialPassword);
  }

  @override
  void didUpdateWidget(covariant ConnectScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialProfile?.id != oldWidget.initialProfile?.id &&
        widget.initialProfile != null) {
      _applyProfile(widget.initialProfile, widget.initialPassword);
    }
  }

  void _applyProfile(ConnectionProfile? profile, String password) {
    if (profile == null) return;
    setState(() {
      _editingId = profile.id;
      _protocol = profile.protocol;
      _addressMode = profile.addressMode;
      _nameCtrl.text = profile.name;
      _hostCtrl.text = profile.host;
      _portCtrl.text = profile.port.toString();
      _userCtrl.text = profile.username;
      _domainCtrl.text = profile.domain;
      _passCtrl.text = password;
      _savePassword = profile.savePassword;
      _useTls = profile.useTls;
    });
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _domainCtrl.dispose();
    super.dispose();
  }

  void _switchProtocol(RemoteProtocol next) {
    if (_protocol == next) return;
    final currentPort = int.tryParse(_portCtrl.text.trim());
    final wasDefault = currentPort == null ||
        currentPort == RemoteProtocol.rdp.defaultPort ||
        currentPort == RemoteProtocol.vnc.defaultPort;
    setState(() {
      _protocol = next;
      if (wasDefault) {
        _portCtrl.text = next.defaultPort.toString();
      }
    });
  }

  ConnectionProfile _buildProfile() {
    final host = _hostCtrl.text.trim();
    final port = int.tryParse(_portCtrl.text.trim()) ?? _protocol.defaultPort;
    final name = _nameCtrl.text.trim().isEmpty
        ? '${_protocol.label} — $host'
        : _nameCtrl.text.trim();
    return ConnectionProfile(
      id: _editingId ?? DateTime.now().microsecondsSinceEpoch.toString(),
      name: name,
      protocol: _protocol,
      addressMode: _addressMode,
      host: host,
      port: port,
      username: _userCtrl.text.trim(),
      domain: _domainCtrl.text.trim(),
      savePassword: _savePassword,
      useTls: _useTls,
      lastConnectedAt: DateTime.now(),
    );
  }

  Future<void> _submitConnect() async {
    if (!_formKey.currentState!.validate()) return;
    final profile = _buildProfile();
    await widget.onConnect(profile, _passCtrl.text);
  }

  Future<void> _submitSave() async {
    if (!_formKey.currentState!.validate()) return;
    final profile = _buildProfile();
    await widget.onSaveOnly(profile, _passCtrl.text);
    if (!mounted) return;
    setState(() => _editingId = profile.id);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Profile सुरक्षित रूप से सहेजा गया')),
    );
  }

  void _showRdpPreview() {
    if (!_formKey.currentState!.validate()) return;
    final profile = _buildProfile();
    final rdpText = RdpService.generateRdpFile(profile);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '.rdp Configuration Preview',
              style: Theme.of(ctx).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SelectableText(
                rdpText,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: rdpText));
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('.rdp config copied')),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('Copy'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await widget.onShareRdp(profile);
                    },
                    icon: const Icon(Icons.share_rounded, size: 18),
                    label: const Text('Share .rdp'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  TextInputType _hostKeyboardType() {
    switch (_addressMode) {
      case AddressMode.ipv4:
        return const TextInputType.numberWithOptions(decimal: true);
      case AddressMode.ipv6:
      case AddressMode.hostname:
        return TextInputType.url;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final portPresets =
        _protocol == RemoteProtocol.rdp ? [3389, 3390, 3388] : [5900, 5901, 5902];

    return SafeArea(
      child: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            // Protocol selector
            Text(
              'प्रोटोकॉल चुनें (Protocol)',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 8),
            SegmentedButton<RemoteProtocol>(
              segments: const [
                ButtonSegment(
                  value: RemoteProtocol.rdp,
                  icon: Icon(Icons.desktop_windows_rounded),
                  label: Text('RDP (:3389)'),
                ),
                ButtonSegment(
                  value: RemoteProtocol.vnc,
                  icon: Icon(Icons.monitor_rounded),
                  label: Text('VNC (:5900)'),
                ),
              ],
              selected: {_protocol},
              onSelectionChanged: (s) => _switchProtocol(s.first),
            ),
            const SizedBox(height: 16),

            // Connection card
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: colorScheme.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Optional Profile Name
                    TextFormField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Connection Name (वैकल्पिक)',
                        hintText: 'Office PC / Home Server',
                        prefixIcon: Icon(Icons.label_outline_rounded),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Server Address Mode chips
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Server Address (IP पता)',
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                        Wrap(
                          spacing: 6,
                          children: AddressMode.values.map((mode) {
                            final selected = _addressMode == mode;
                            return ChoiceChip(
                              label: Text(mode.label),
                              selected: selected,
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) =>
                                  setState(() => _addressMode = mode),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _hostCtrl,
                      keyboardType: _hostKeyboardType(),
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: _addressMode == AddressMode.hostname
                            ? 'Hostname / IP Address'
                            : '${_addressMode.label} Address',
                        hintText: _addressMode.hint,
                        prefixIcon: const Icon(Icons.dns_rounded),
                        border: const OutlineInputBorder(),
                      ),
                      validator: (v) =>
                          ConnectionValidators.validateHost(v, _addressMode),
                    ),
                    const SizedBox(height: 16),

                    // Port number + quick preset chips
                    TextFormField(
                      controller: _portCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(5),
                      ],
                      decoration: InputDecoration(
                        labelText: 'Port Number (पोर्ट नंबर)',
                        hintText: _protocol.defaultPort.toString(),
                        prefixIcon: const Icon(Icons.settings_ethernet_rounded),
                        border: const OutlineInputBorder(),
                      ),
                      validator: ConnectionValidators.validatePort,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Quick Ports:',
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                        ...portPresets.map(
                          (p) => ActionChip(
                            label: Text('$p'),
                            visualDensity: VisualDensity.compact,
                            onPressed: () =>
                                setState(() => _portCtrl.text = '$p'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Authentication card
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: colorScheme.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Authentication (लॉगिन जानकारी)',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _userCtrl,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: _protocol == RemoteProtocol.rdp
                            ? 'Username (यूज़रनेम)'
                            : 'Username (वैकल्पिक — VNC)',
                        hintText: 'administrator',
                        prefixIcon: const Icon(Icons.person_outline_rounded),
                        border: const OutlineInputBorder(),
                      ),
                      validator: (v) =>
                          ConnectionValidators.validateUsername(v, _protocol),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _passCtrl,
                      obscureText: _obscurePassword,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: 'Password (पासवर्ड)',
                        prefixIcon: const Icon(Icons.lock_outline_rounded),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          tooltip: _obscurePassword ? 'Show password' : 'Hide',
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_rounded
                                : Icons.visibility_off_rounded,
                          ),
                          onPressed: () => setState(
                            () => _obscurePassword = !_obscurePassword,
                          ),
                        ),
                      ),
                      validator: (v) => ConnectionValidators.validatePassword(v),
                    ),
                    if (_protocol == RemoteProtocol.rdp) ...[
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _domainCtrl,
                        autocorrect: false,
                        decoration: const InputDecoration(
                          labelText: 'Domain (वैकल्पिक — RDP)',
                          hintText: 'WORKGROUP',
                          prefixIcon: Icon(Icons.business_outlined),
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('TLS / NLA (CredSSP)'),
                        subtitle: const Text('सुरक्षित RDP ऑथेंटिकेशन'),
                        value: _useTls,
                        onChanged: (v) => setState(() => _useTls = v),
                      ),
                    ],
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Password सुरक्षित रूप से सहेजें'),
                      subtitle: const Text('Android Keystore / iOS Keychain'),
                      value: _savePassword,
                      onChanged: (v) => setState(() => _savePassword = v),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),

            // Primary action buttons
            FilledButton.icon(
              onPressed: widget.isConnecting ? null : _submitConnect,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: widget.isConnecting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.link_rounded),
              label: Text(
                widget.isConnecting
                    ? 'Connecting...'
                    : 'Connect (${_protocol.label})',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _submitSave,
                    icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                    label: const Text('Save Profile'),
                  ),
                ),
                if (_protocol == RemoteProtocol.rdp) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _showRdpPreview,
                      icon: const Icon(Icons.description_outlined, size: 18),
                      label: const Text('.rdp File'),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
