import 'package:flutter/material.dart';

/// Sharing settings view for enabling/disabling sharing and configuring permissions.
class SharingSettingsView extends StatelessWidget {
  const SharingSettingsView({
    super.key,
    required this.isServerRunning,
    required this.beadlineUrl,
    required this.port,
    required this.onToggleSharing,
    required this.onPortChanged,
    required this.activeSessionCount,
    required this.onManageAllowedDevices,
    required this.onManagePermissions,
  });

  final bool isServerRunning;
  final String? beadlineUrl;
  final int port;
  final void Function(bool enable) onToggleSharing;
  final void Function(int port) onPortChanged;
  final int activeSessionCount;
  final VoidCallback onManageAllowedDevices;
  final VoidCallback onManagePermissions;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Main toggle
        SwitchListTile(
          secondary: Icon(
            Icons.share,
            color: isServerRunning ? Colors.green : Colors.grey,
          ),
          title: const Text('Enable Library Sharing'),
          subtitle: Text(isServerRunning ? 'Server running' : 'Server stopped'),
          value: isServerRunning,
          onChanged: onToggleSharing,
        ),

        const Divider(),

        // Port configuration
        ListTile(
          leading: const Icon(Icons.settings_ethernet),
          title: const Text('Port'),
          subtitle: Text('Current: $port'),
          trailing: SizedBox(
            width: 100,
            child: TextField(
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                hintText: 'Port',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onSubmitted: (val) {
                final p = int.tryParse(val);
                if (p != null && p > 0 && p <= 65535) {
                  onPortChanged(p);
                }
              },
            ),
          ),
        ),

        if (isServerRunning && beadlineUrl != null) ...[
          const Divider(),
          Card(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Text('Server URL:', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 8),
                  SelectableText(
                    beadlineUrl!,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Text('Active sessions: $activeSessionCount'),
                ],
              ),
            ),
          ),
        ],

        const Divider(),

        // Management buttons
        ListTile(
          leading: const Icon(Icons.devices),
          title: const Text('Manage Allowed Devices'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onManageAllowedDevices,
        ),
        ListTile(
          leading: const Icon(Icons.lock),
          title: const Text('Sharing Permissions'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onManagePermissions,
        ),
      ],
    );
  }
}
