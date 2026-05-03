import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/room_service.dart';
import '../../viewmodels/room_view_model.dart';

/// View for discovering and joining LAN rooms.
class RoomJoinView extends StatefulWidget {
  const RoomJoinView({super.key});

  @override
  State<RoomJoinView> createState() => _RoomJoinViewState();
}

class _RoomJoinViewState extends State<RoomJoinView> {
  final _urlController = TextEditingController();
  bool _isJoining = false;
  String? _joinError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<RoomViewModel>().startDiscovering();
    });
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Join a Room'),
      ),
      body: Consumer<RoomViewModel>(
        builder: (context, roomVM, child) {
          if (roomVM.isGuest) {
            return _buildConnectedState(context, roomVM);
          }
          return _buildDisconnectedState(context, roomVM);
        },
      ),
    );
  }

  Widget _buildConnectedState(BuildContext context, RoomViewModel roomVM) {
    return Center(
      child: Card(
        margin: const EdgeInsets.all(32),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.link, size: 48, color: Colors.green),
              const SizedBox(height: 16),
              Text(
                'Connected to ${roomVM.activeRoom.remoteHostName ?? "unknown"}',
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'You are currently a participant in this room.',
                style: Theme.of(context).textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () async {
                  await roomVM.leaveRoom();
                },
                icon: const Icon(Icons.logout),
                label: const Text('Leave Room'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDisconnectedState(BuildContext context, RoomViewModel roomVM) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Manual connection
        _buildCard(
          context,
          title: 'Manual Connection',
          icon: Icons.edit,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _urlController,
                    decoration: const InputDecoration(
                      hintText: 'beadline://host:port',
                      labelText: 'Server URL',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: (_) => _connectToUrl(context, roomVM),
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
                          : () => _connectToUrl(context, roomVM),
                      icon: _isJoining
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                              ),
                            )
                          : const Icon(Icons.link),
                      label: Text(_isJoining ? 'Connecting...' : 'Connect'),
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
          title: 'Nearby Rooms',
          icon: Icons.wifi_find,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text('LAN Discovery'),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () => roomVM.startDiscovering(),
                        icon: const Icon(Icons.refresh, size: 16),
                        label: const Text('Refresh'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ValueListenableBuilder<List<DiscoveredRoom>>(
                    valueListenable: roomVM.nearbyRooms,
                    builder: (context, rooms, _) {
                      if (rooms.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.all(16),
                          child: Center(
                            child: Text(
                              'No nearby rooms found.\n'
                              'Make sure other devices are sharing their room.',
                              textAlign: TextAlign.center,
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
                            onTap: () =>
                                _connectToUrl(context, roomVM, room.serverUrl),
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
          title: 'Scan QR Code',
          icon: Icons.qr_code_scanner,
          children: [
            ListTile(
              leading: const Icon(Icons.qr_code),
              title: const Text('Scan QR Code'),
              subtitle: const Text(
                'Ask the host to show their room QR code',
              ),
              onTap: () {
                // QR scanning will be implemented later
                ScaffoldMessenger.of(context).showSnackBar(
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

  Future<void> _connectToUrl(
    BuildContext context,
    RoomViewModel roomVM, [
    String? url,
  ]) async {
    final targetUrl = url ?? _urlController.text.trim();
    if (targetUrl.isEmpty) return;

    setState(() {
      _isJoining = true;
      _joinError = null;
    });

    try {
      await roomVM.joinRoom(targetUrl);
    } catch (e) {
      setState(() {
        _joinError = 'Failed to connect: $e';
      });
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
