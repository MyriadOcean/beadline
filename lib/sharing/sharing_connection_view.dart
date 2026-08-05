import 'package:flutter/material.dart';

/// Sharing connection view for discovering and connecting to servers.
class SharingConnectionView extends StatelessWidget {
  const SharingConnectionView({
    super.key,
    required this.nearbyServers,
    required this.connectionState,
    required this.beadlineUrl,
    required this.onConnectManual,
    required this.onConnectDiscovered,
    required this.onDisconnect,
    required this.onScanQr,
  });

  final List<String> nearbyServers;
  final String? connectionState;
  final String? beadlineUrl;
  final void Function(String url) onConnectManual;
  final void Function(String url) onConnectDiscovered;
  final VoidCallback onDisconnect;
  final VoidCallback onScanQr;

  @override
  Widget build(BuildContext context) {
    final connected = connectionState == 'connected';

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Connection status
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      connected ? Icons.link : Icons.link_off,
                      color: connected ? Colors.green : Colors.grey,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      connected
                          ? 'Connected'
                          : (connectionState ?? 'Disconnected'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                ),
                if (connected) ...[
                  const SizedBox(height: 8),
                  Text('Server: ${beadlineUrl ?? 'Unknown'}'),
                  const SizedBox(height: 8),
                  ElevatedButton.icon(
                    onPressed: onDisconnect,
                    icon: const Icon(Icons.close),
                    label: const Text('Disconnect'),
                  ),
                ],
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),

        // Nearby servers
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Nearby Servers',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                if (nearbyServers.isEmpty)
                  const Text('No nearby servers found.')
                else
                  ...nearbyServers.map(
                    (url) => ListTile(
                      leading: const Icon(Icons.computer),
                      title: Text(url),
                      trailing: const Icon(Icons.arrow_forward),
                      onTap: () => onConnectDiscovered(url),
                    ),
                  ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),

        // Manual connection
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Manual Connection',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        decoration: const InputDecoration(
                          hintText: 'beadline://host:port',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onSubmitted: onConnectManual,
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: onScanQr,
                      child: const Text('Scan QR'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
