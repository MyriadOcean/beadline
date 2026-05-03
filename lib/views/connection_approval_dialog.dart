import 'package:flutter/material.dart';

/// Dialog for approving or denying an incoming sharing connection.
///
/// Shows the client device name and offers three options:
/// Deny, Allow Once, and Always Allow.
class ConnectionApprovalDialog extends StatelessWidget {
  const ConnectionApprovalDialog({
    super.key,
    required this.deviceName,
    required this.deviceId,
    required this.onDeny,
    required this.onAllowOnce,
    required this.onAlwaysAllow,
  });

  final String deviceName;
  final String deviceId;
  final VoidCallback onDeny;
  final VoidCallback onAllowOnce;
  final VoidCallback onAlwaysAllow;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Connection Request'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('A device wants to connect to your library:'),
          const SizedBox(height: 12),
          Text(deviceName, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text('Device ID: $deviceId', style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
      actions: [
        TextButton(
          onPressed: onDeny,
          child: const Text('Deny'),
        ),
        TextButton(
          onPressed: onAllowOnce,
          child: const Text('Allow Once'),
        ),
        FilledButton(
          onPressed: onAlwaysAllow,
          child: const Text('Always Allow'),
        ),
      ],
    );
  }
}
