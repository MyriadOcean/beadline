import 'package:flutter/material.dart';
import '../core/snackbar_helper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../i18n/translations.g.dart';
import 'room_service.dart';
import 'room_view_model.dart';

/// View for discovering and joining LAN rooms.
///
/// Manual connections are entered in a dialog (opened from the button at the
/// top); tapping a nearby room tries to join directly — only when the room is
/// protected by an access code does the dialog open to ask for it.
class RoomJoinView extends ConsumerStatefulWidget {
  const RoomJoinView({super.key});

  @override
  ConsumerState<RoomJoinView> createState() => _RoomJoinViewState();
}

class _RoomJoinViewState extends ConsumerState<RoomJoinView> {
  bool _hasScanned = false;
  VoidCallback? _nearbyListener;

  /// Server URL currently being joined (shows a spinner on that tile).
  String? _joiningServerUrl;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final roomVM = ref.read(roomViewModelProvider.notifier);
      roomVM.startDiscovering();
      // Mark scanned after first poll cycle (3s)
      _nearbyListener = () {
        if (!_hasScanned && mounted) {
          setState(() => _hasScanned = true);
        }
      };
      roomVM.nearbyRooms.addListener(_nearbyListener!);
    });
  }

  @override
  void dispose() {
    if (_nearbyListener != null) {
      // Use ref before it becomes unsafe
      try {
        ref
            .read(roomViewModelProvider.notifier)
            .nearbyRooms
            .removeListener(_nearbyListener!);
      } catch (_) {}
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.t.room.joinRoom)),
      body: Builder(
        builder: (context) {
          final roomNotifier = ref.read(roomViewModelProvider.notifier);
          if (roomNotifier.isGuest) {
            return _buildConnectedInfo(context, roomNotifier);
          }
          return _buildDisconnectedState(context);
        },
      ),
    );
  }

  Widget _buildConnectedInfo(BuildContext context, RoomNotifier roomVM) {
    final hostName = (roomVM.activeRoom.remoteHostName ?? '').isNotEmpty
        ? roomVM.activeRoom.remoteHostName!
        : roomVM.effectiveRoom.name;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.link, size: 48, color: Colors.green),
            const SizedBox(height: 16),
            Text(
              context.t.room.connectedTo.replaceAll('{name}', hostName),
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              context.t.room.connectedToDesc,
              style: Theme.of(context).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => context.pop(),
              icon: const Icon(Icons.arrow_back),
              label: Text(context.t.common.back),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDisconnectedState(BuildContext context) {
    final roomVM = ref.read(roomViewModelProvider.notifier);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Manual connection: opens a dialog (URL + access code).
        Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: FilledButton.icon(
            onPressed: () => _openConnectDialog(context),
            icon: const Icon(Icons.link),
            label: Text(context.t.room.manualConnection),
          ),
        ),
        // Nearby rooms
        _buildCard(
          context,
          title: context.t.room.nearbyRooms,
          icon: Icons.wifi_find,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(context.t.room.lanDiscovery),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () => ref
                            .read(roomViewModelProvider.notifier)
                            .startDiscovering(),
                        icon: const Icon(Icons.refresh, size: 16),
                        label: Text(context.t.room.refresh),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ValueListenableBuilder<List<DiscoveredRoom>>(
                    valueListenable: roomVM.nearbyRooms,
                    builder: (context, rooms, _) {
                      if (rooms.isEmpty) {
                        if (!_hasScanned) {
                          return const Padding(
                            padding: EdgeInsets.all(24),
                            child: Center(
                              child: Column(
                                children: [
                                  SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                  SizedBox(height: 12),
                                  Text('Scanning for nearby rooms...'),
                                ],
                              ),
                            ),
                          );
                        }
                        return Padding(
                          padding: const EdgeInsets.all(16),
                          child: Center(
                            child: Column(
                              children: [
                                Icon(
                                  Icons.wifi_find,
                                  size: 32,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant
                                      .withValues(alpha: 0.4),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  context.t.room.noNearbyRooms,
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      return Column(
                        children: rooms.map((room) {
                          final joining = _joiningServerUrl == room.serverUrl;
                          return ListTile(
                            leading: const Icon(Icons.computer),
                            title: Text(room.name),
                            subtitle: Text(room.serverUrl),
                            trailing: joining
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.arrow_forward),
                            // Tapping a nearby room joins directly; rooms
                            // protected by an access code are denied by the
                            // server, which then prompts for the code.
                            onTap: () => _joinDiscoveredRoom(context, room),
                          );
                        }).toList(),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        // QR code hint
        _buildCard(
          context,
          title: context.t.room.scanQr,
          icon: Icons.qr_code_scanner,
          children: [
            ListTile(
              leading: const Icon(Icons.qr_code),
              title: Text(context.t.room.scanQr),
              subtitle: Text(context.t.room.scanQrDesc),
              onTap: () {
                safeSnackBar(
                  context,
                  const SnackBar(
                    content: Text('QR scanning is not yet implemented.'),
                  ),
                );
              },
            ),
          ],
        ),
      ],
    );
  }

  /// Open the connect dialog. When [url] is given (discovered room) the URL
  /// field is hidden and only the access code is asked for — set
  /// [requiresCode] when the server already denied a code-less join.
  Future<void> _openConnectDialog(
    BuildContext context, {
    String? url,
    bool requiresCode = false,
  }) async {
    final joined = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _ConnectRoomDialog(initialUrl: url, requiresCode: requiresCode),
    );
    if (joined == true && mounted && context.canPop()) {
      context.pop(true);
    }
  }

  /// Join a discovered room directly (open rooms need no code at all). Only
  /// when the server denies the code-less handshake do we ask for the code.
  Future<void> _joinDiscoveredRoom(
    BuildContext context,
    DiscoveredRoom room,
  ) async {
    if (_joiningServerUrl != null) return;
    setState(() => _joiningServerUrl = room.serverUrl);
    try {
      await ref
          .read(roomViewModelProvider.notifier)
          .joinRoom(room.serverUrl);
      if (mounted && context.canPop()) {
        context.pop(true);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _joiningServerUrl = null);
      final msg = '$e';
      if (msg.contains('wrong_code')) {
        // The room is protected: open the dialog asking for the code.
        await _openConnectDialog(context, url: room.serverUrl, requiresCode: true);
      } else {
        safeSnackBar(context, SnackBar(content: Text('Failed to connect: $msg')));
      }
    }
  }

  Widget _buildCard(
    BuildContext context, {
    required String title,
    required IconData icon,
    required List<Widget> children,
  }) {
    final theme = Theme.of(context);
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Row(
              children: [
                Icon(icon, color: theme.colorScheme.primary, size: 20),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          ...children,
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// Dialog for connecting to a room. The access-code field is only shown when
/// the room is known to be protected ([requiresCode], discovered rooms that
/// denied a code-less join) or after a code-less join attempt was denied by
/// the server (manual connections).
class _ConnectRoomDialog extends ConsumerStatefulWidget {
  const _ConnectRoomDialog({this.initialUrl, this.requiresCode = false});

  /// When set, the room URL is fixed (discovered room) and only the access
  /// code is asked for.
  final String? initialUrl;

  /// Whether the room is known to require an access code up front.
  final bool requiresCode;

  @override
  ConsumerState<_ConnectRoomDialog> createState() => _ConnectRoomDialogState();
}

class _ConnectRoomDialogState extends ConsumerState<_ConnectRoomDialog> {
  final _urlController = TextEditingController();
  final _codeController = TextEditingController();
  bool _obscureCode = true;
  bool _isJoining = false;
  String? _joinError;

  /// Becomes true after the server denied a code-less join (manual
  /// connections): reveals the access-code field.
  bool _codeRevealed = false;

  @override
  void dispose() {
    _urlController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showUrlField = widget.initialUrl == null;
    final showCodeField = widget.requiresCode || _codeRevealed;
    return AlertDialog(
      title: Text(
        showUrlField
            ? context.t.room.manualConnection
            : context.t.room.enterAccessCode,
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!showUrlField) ...[
              Text(
                widget.initialUrl!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
            ],
            if (showUrlField)
              TextField(
                controller: _urlController,
                decoration: InputDecoration(
                  hintText: 'beadline://host:port',
                  labelText: context.t.room.serverUrl,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onSubmitted: (_) => _connect(),
              ),
            if (showUrlField) const SizedBox(height: 12),
            if (showCodeField)
              TextField(
                controller: _codeController,
                obscureText: _obscureCode,
                decoration: InputDecoration(
                  hintText: context.t.room.accessCodeHint,
                  labelText: context.t.room.accessCode,
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureCode ? Icons.visibility_off : Icons.visibility,
                      size: 18,
                    ),
                    onPressed: () =>
                        setState(() => _obscureCode = !_obscureCode),
                  ),
                ),
                onSubmitted: (_) => _connect(),
              ),
            if (_joinError != null) ...[
              const SizedBox(height: 12),
              Text(
                _joinError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isJoining ? null : () => Navigator.pop(context),
          child: Text(context.t.common.cancel),
        ),
        FilledButton.icon(
          onPressed: _isJoining ? null : _connect,
          icon: _isJoining
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.link, size: 18),
          label: Text(
            _isJoining ? context.t.room.connecting : context.t.room.connect,
          ),
        ),
      ],
    );
  }

  Future<void> _connect() async {
    final rawUrl = widget.initialUrl ?? _urlController.text.trim();
    if (rawUrl.isEmpty) return;

    // Auto-add beadline:// prefix if missing
    final targetUrl = rawUrl.startsWith('beadline://')
        ? rawUrl
        : 'beadline://$rawUrl';

    setState(() {
      _isJoining = true;
      _joinError = null;
    });

    try {
      final code = _codeController.text.trim();
      final codeProvided =
          (widget.requiresCode || _codeRevealed) && code.isNotEmpty;
      await ref
          .read(roomViewModelProvider.notifier)
          .joinRoom(targetUrl, accessCode: codeProvided ? code : null);
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        final msg = '$e';
        final isWrongCode = msg.contains('wrong_code');
        setState(() {
          if (isWrongCode) {
            // A code-less join was denied (or the entered code is wrong):
            // reveal the code field and guide the user.
            _codeRevealed = true;
            final hadCode = _codeController.text.trim().isNotEmpty;
            _joinError = hadCode
                ? context.t.room.incorrectPassword
                : context.t.room.roomRequiresCode;
          } else {
            _joinError = 'Failed to connect: $msg';
          }
          _isJoining = false;
        });
      }
    }
  }
}
