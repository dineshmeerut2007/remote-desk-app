import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/connection_profile.dart';
import '../services/rdp_service.dart';
import '../services/vnc_client.dart';

class SessionScreen extends StatefulWidget {
  const SessionScreen({
    super.key,
    required this.activeProfile,
    required this.vncClient,
    required this.rdpProbe,
    required this.statusMessage,
    required this.onDisconnect,
    required this.onOpenExternalRdp,
    required this.onShareRdpFile,
    required this.onTryNativeFreeRdp,
  });

  final ConnectionProfile? activeProfile;
  final VncClient vncClient;
  final RdpProbeResult? rdpProbe;
  final String statusMessage;
  final Future<void> Function() onDisconnect;
  final Future<void> Function(ConnectionProfile profile) onOpenExternalRdp;
  final Future<void> Function(ConnectionProfile profile) onShareRdpFile;
  final Future<void> Function(ConnectionProfile profile) onTryNativeFreeRdp;

  @override
  State<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends State<SessionScreen> {
  StreamSubscription<VncFrame>? _frameSub;
  ui.Image? _currentImage;
  bool _rightClickMode = false;

  @override
  void initState() {
    super.initState();
    _frameSub = widget.vncClient.frames.listen(_decodeFrame);
  }

  Future<void> _decodeFrame(VncFrame frame) async {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      frame.rgbaPixels,
      frame.width,
      frame.height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    final img = await completer.future;
    if (!mounted) {
      img.dispose();
      return;
    }
    final old = _currentImage;
    setState(() => _currentImage = img);
    old?.dispose();
  }

  @override
  void dispose() {
    _frameSub?.cancel();
    _currentImage?.dispose();
    super.dispose();
  }

  void _sendPointerFromTap(TapDownDetails details, Size renderedSize) {
    final img = _currentImage;
    if (img == null || !widget.vncClient.isConnected) return;
    final x = (details.localPosition.dx / renderedSize.width * img.width).round();
    final y =
        (details.localPosition.dy / renderedSize.height * img.height).round();
    final mask = _rightClickMode ? 4 : 1;
    widget.vncClient.sendPointerEvent(x, y, buttonMask: mask);
    widget.vncClient.sendPointerEvent(x, y, buttonMask: 0);
  }

  void _openKeyboardDialog() {
    final ctrl = TextEditingController();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          MediaQuery.of(ctx).viewInsets.bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Send Keyboard Input (VNC)',
              style: Theme.of(ctx).textTheme.titleSmall,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Type text to send to remote desktop...',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (value) {
                widget.vncClient.sendText('$value\n');
                Navigator.pop(ctx);
              },
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                ActionChip(
                  label: const Text('Enter'),
                  onPressed: () =>
                      widget.vncClient.sendKeyTap(VncClient.keyReturn),
                ),
                ActionChip(
                  label: const Text('Tab'),
                  onPressed: () =>
                      widget.vncClient.sendKeyTap(VncClient.keyTab),
                ),
                ActionChip(
                  label: const Text('Esc'),
                  onPressed: () =>
                      widget.vncClient.sendKeyTap(VncClient.keyEscape),
                ),
                ActionChip(
                  label: const Text('Bksp'),
                  onPressed: () =>
                      widget.vncClient.sendKeyTap(VncClient.keyBackSpace),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () {
                widget.vncClient.sendText(ctrl.text);
                Navigator.pop(ctx);
              },
              child: const Text('Send Text'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.activeProfile;
    final colorScheme = Theme.of(context).colorScheme;

    if (profile == null) {
      return SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.screen_share_outlined,
                  size: 52,
                  color: colorScheme.outline,
                ),
                const SizedBox(height: 12),
                Text(
                  'कोई Active Session नहीं है',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  'Connect tab में जाकर IP address, Port, Username और Password भरकर Connect दबाएँ।',
                  textAlign: TextAlign.center,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (profile.protocol == RemoteProtocol.rdp) {
      final probe = widget.rdpProbe;
      final reachable = probe?.reachable ?? false;
      final rdpConfig = RdpService.generateRdpFile(profile);

      return SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: colorScheme.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          reachable
                              ? Icons.check_circle_rounded
                              : Icons.info_outline_rounded,
                          color: reachable
                              ? Colors.green
                              : colorScheme.error,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            reachable
                                ? 'RDP Server Reachable'
                                : 'RDP Handshake Status',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        if (probe != null)
                          Chip(
                            label: Text('${probe.latencyMs} ms'),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      probe?.message ?? widget.statusMessage,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const Divider(height: 24),
                    _InfoRow('Endpoint', profile.endpoint),
                    _InfoRow(
                      'Username',
                      profile.qualifiedUsername.isEmpty
                          ? '(prompt)'
                          : profile.qualifiedUsername,
                    ),
                    _InfoRow(
                      'Security',
                      probe?.securityProtocol ?? 'Pending',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () => widget.onTryNativeFreeRdp(profile),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Start Embedded RDP Session (FreeRDP)'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => widget.onOpenExternalRdp(profile),
              icon: const Icon(Icons.open_in_new_rounded),
              label: const Text('Open with Installed RDP App (rdp://)'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => widget.onShareRdpFile(profile),
              icon: const Icon(Icons.share_rounded),
              label: const Text('Share / Export .rdp File'),
            ),
            const SizedBox(height: 16),
            Text(
              'Generated .rdp Config',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SelectableText(
                rdpConfig,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: rdpConfig));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('.rdp config copied')),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('Copy Config'),
                  ),
                ),
                Expanded(
                  child: TextButton.icon(
                    onPressed: widget.onDisconnect,
                    icon: Icon(Icons.close_rounded, color: colorScheme.error),
                    label: Text(
                      'Close Session',
                      style: TextStyle(color: colorScheme.error),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    // Live VNC Framebuffer Viewer
    final connected = widget.vncClient.isConnected;
    return SafeArea(
      child: Column(
        children: [
          // Top session status bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHigh,
              border: Border(
                bottom: BorderSide(color: colorScheme.outlineVariant),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.circle,
                  size: 10,
                  color: connected ? Colors.green : colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${profile.endpoint} · ${widget.vncClient.width}x${widget.vncClient.height}',
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  '${widget.vncClient.latencyMs} ms',
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),

          // Viewport
          Expanded(
            child: Container(
              color: Colors.black,
              alignment: Alignment.center,
              child: _currentImage == null
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (connected)
                          const CircularProgressIndicator(color: Colors.white),
                        const SizedBox(height: 12),
                        Text(
                          widget.statusMessage,
                          style: const TextStyle(color: Colors.white70),
                        ),
                      ],
                    )
                  : InteractiveViewer(
                      minScale: 0.5,
                      maxScale: 4.0,
                      child: LayoutBuilder(
                        builder: (ctx, constraints) {
                          final img = _currentImage!;
                          final aspect = img.width / img.height;
                          final size = Size(
                            constraints.maxWidth,
                            constraints.maxWidth / aspect,
                          );
                          return GestureDetector(
                            onTapDown: (d) => _sendPointerFromTap(d, size),
                            child: CustomPaint(
                              size: size,
                              painter: _FramePainter(img),
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ),

          // Compact mobile remote control toolbar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHigh,
              border: Border(
                top: BorderSide(color: colorScheme.outlineVariant),
              ),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _ToolButton(
                    icon: Icons.keyboard_rounded,
                    label: 'Keys',
                    onTap: _openKeyboardDialog,
                  ),
                  _ToolButton(
                    icon: Icons.mouse_rounded,
                    label: _rightClickMode ? 'R-Click' : 'L-Click',
                    active: _rightClickMode,
                    onTap: () =>
                        setState(() => _rightClickMode = !_rightClickMode),
                  ),
                  _ToolButton(
                    icon: Icons.security_rounded,
                    label: 'C+A+D',
                    onTap: widget.vncClient.sendCtrlAltDel,
                  ),
                  _ToolButton(
                    icon: Icons.refresh_rounded,
                    label: 'Refresh',
                    onTap: () => widget.vncClient
                        .requestFramebufferUpdate(incremental: false),
                  ),
                  _ToolButton(
                    icon: Icons.call_end_rounded,
                    label: 'End',
                    danger: true,
                    onTap: widget.onDisconnect,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 13,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fg = danger
        ? cs.error
        : active
            ? cs.primary
            : cs.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: TextButton.icon(
        onPressed: onTap,
        style: TextButton.styleFrom(
          foregroundColor: fg,
          backgroundColor: active ? cs.primaryContainer : null,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        ),
        icon: Icon(icon, size: 18),
        label: Text(label, style: const TextStyle(fontSize: 12)),
      ),
    );
  }
}

class _FramePainter extends CustomPainter {
  _FramePainter(this.image);
  final ui.Image image;

  @override
  void paint(Canvas canvas, Size size) {
    paintImage(
      canvas: canvas,
      rect: Offset.zero & size,
      image: image,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(covariant _FramePainter oldDelegate) =>
      !identical(oldDelegate.image, image);
}
