import 'package:flutter/material.dart';

import '../models/connection_profile.dart';

class SavedScreen extends StatefulWidget {
  const SavedScreen({
    super.key,
    required this.profiles,
    required this.onConnect,
    required this.onEdit,
    required this.onDelete,
  });

  final List<ConnectionProfile> profiles;
  final Future<void> Function(ConnectionProfile profile) onConnect;
  final Future<void> Function(ConnectionProfile profile) onEdit;
  final Future<void> Function(ConnectionProfile profile) onDelete;

  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  String _query = '';
  RemoteProtocol? _filter;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final filtered = widget.profiles.where((p) {
      if (_filter != null && p.protocol != _filter) return false;
      if (_query.isEmpty) return true;
      final q = _query.toLowerCase();
      return p.name.toLowerCase().contains(q) ||
          p.host.toLowerCase().contains(q) ||
          p.username.toLowerCase().contains(q);
    }).toList();

    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              decoration: InputDecoration(
                hintText: 'Search IP, name, or username...',
                prefixIcon: const Icon(Icons.search_rounded),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v.trim()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                FilterChip(
                  label: const Text('All'),
                  selected: _filter == null,
                  onSelected: (_) => setState(() => _filter = null),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('RDP'),
                  selected: _filter == RemoteProtocol.rdp,
                  onSelected: (_) => setState(() => _filter = RemoteProtocol.rdp),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('VNC'),
                  selected: _filter == RemoteProtocol.vnc,
                  onSelected: (_) => setState(() => _filter = RemoteProtocol.vnc),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.devices_other_rounded,
                            size: 48,
                            color: colorScheme.outline,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            widget.profiles.isEmpty
                                ? 'अभी कोई कनेक्शन सहेजा नहीं गया है'
                                : 'कोई matching connection नहीं मिला',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Connect tab से IP, port और login जानकारी जोड़कर Save करें।',
                            textAlign: TextAlign.center,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (ctx, index) {
                      final p = filtered[index];
                      return Card(
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(color: colorScheme.outlineVariant),
                        ),
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          leading: CircleAvatar(
                            backgroundColor: colorScheme.primaryContainer,
                            child: Icon(
                              p.protocol == RemoteProtocol.rdp
                                  ? Icons.desktop_windows_rounded
                                  : Icons.monitor_rounded,
                              color: colorScheme.onPrimaryContainer,
                            ),
                          ),
                          title: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  p.name,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: colorScheme.secondaryContainer,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  p.protocol.label,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: colorScheme.onSecondaryContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              '${p.endpoint} · ${p.qualifiedUsername.isEmpty ? "No username" : p.qualifiedUsername}',
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          onTap: () => widget.onConnect(p),
                          trailing: PopupMenuButton<String>(
                            onSelected: (value) async {
                              if (value == 'connect') {
                                await widget.onConnect(p);
                              } else if (value == 'edit') {
                                await widget.onEdit(p);
                              } else if (value == 'delete') {
                                await widget.onDelete(p);
                              }
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'connect',
                                child: Text('Connect'),
                              ),
                              PopupMenuItem(
                                value: 'edit',
                                child: Text('Edit'),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text('Delete'),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
