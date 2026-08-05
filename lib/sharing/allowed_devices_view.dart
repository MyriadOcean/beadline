import 'package:flutter/material.dart';
import '../models/allowed_device.dart';

/// View for managing always-allowed sharing devices.
class AllowedDevicesView extends StatelessWidget {
  const AllowedDevicesView({
    super.key,
    required this.devices,
    required this.onRevoke,
  });

  final List<AllowedDevice> devices;
  final void Function(String deviceId) onRevoke;

  @override
  Widget build(BuildContext context) {
    if (devices.isEmpty) {
      return const Center(child: Text('No always-allowed devices.'));
    }

    return ListView.builder(
      itemCount: devices.length,
      itemBuilder: (context, index) {
        final device = devices[index];
        return ListTile(
          leading: const Icon(Icons.devices),
          title: Text(device.deviceName),
          subtitle: Text(
            'Allowed since: ${_formatDate(device.firstAllowedAt)}',
          ),
          trailing: IconButton(
            icon: const Icon(Icons.block, color: Colors.red),
            tooltip: 'Revoke access',
            onPressed: () => onRevoke(device.deviceId),
          ),
        );
      },
    );
  }

  String _formatDate(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
}
