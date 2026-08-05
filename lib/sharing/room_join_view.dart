import 'package:flutter/material.dart';
import '../core/snackbar_helper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../i18n/translations.g.dart';
import 'room_service.dart';
import 'room_view_model.dart';

/// View for discovering and joining LAN rooms.
class RoomJoinView extends ConsumerStatefulWidget {
  const RoomJoinView({super.key});

  @override
  ConsumerState<RoomJoinView> createState() => _RoomJoinViewState();
}

class _RoomJoinViewState extends ConsumerState<RoomJoinView> {
  final _urlController = TextEditingController();
  bool _isJoining = false;
  String? _joinError;
  bool _hasScanned = false;
  VoidCallback? _nearbyListener;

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
    _urlController.dispose();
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
        // Manual connection
        _buildCard(
          context,
          title: context.t.room.manualConnection,
          icon: Icons.edit,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _urlController,
                    decoration: InputDecoration(
                      hintText: 'beadline://host:port',
                      labelText: context.t.room.serverUrl,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: (_) => _connectToUrl(context),
                  ),
                  const SizedBox(height: 12),
                  if (_joinError != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _joinError!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _isJoining
                          ? null
                          : () => _connectToUrl(context),
                      icon: _isJoining
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.link),
                      label: Text(
                        _isJoining
                            ? context.t.room.connecting
                            : context.t.room.connect,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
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
                          return ListTile(
                            leading: const Icon(Icons.computer),
                            title: Text(room.name),
                            subtitle: Text(room.serverUrl),
                            trailing: const Icon(Icons.arrow_forward),
                            onTap: () => _connectToUrl(context, room.serverUrl),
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

  Future<void> _connectToUrl(BuildContext context, [String? url]) async {
    final rawUrl = url ?? _urlController.text.trim();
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
      await ref.read(roomViewModelProvider.notifier).joinRoom(targetUrl);
      if (mounted && context.canPop()) {
        context.pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _joinError = 'Failed to connect: $e';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isJoining = false;
        });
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
