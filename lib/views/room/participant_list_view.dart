import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/room/room_role.dart';
import '../../viewmodels/room_view_model.dart';

/// View for managing room participants (host only).
/// Shows the list of connected participants and allows editing their permissions.
class ParticipantListView extends StatelessWidget {
  const ParticipantListView({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<RoomViewModel>(
      builder: (context, roomVM, child) {
        final participants = roomVM.activeRoom.participants;
        final isHost = roomVM.role == RoomRole.host;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Participants'),
          ),
          body: participants.isEmpty
              ? const Center(child: Text('No participants connected.'))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: participants.map((p) {
                    return _ParticipantTile(
                      participant: p,
                      isHost: isHost,
                      onPermissionsChanged: (perms) {
                        roomVM.updateParticipantPermissions(
                          p.deviceId,
                          perms,
                        );
                      },
                    );
                  }).toList(),
                ),
        );
      },
    );
  }
}

class _ParticipantTile extends StatelessWidget {
  const _ParticipantTile({
    required this.participant,
    required this.isHost,
    required this.onPermissionsChanged,
  });

  final dynamic participant;
  final bool isHost;
  final void Function(dynamic) onPermissionsChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isHostParticipant = participant.role == RoomRole.host;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        leading: CircleAvatar(
          backgroundColor: isHostParticipant
              ? theme.colorScheme.primaryContainer
              : theme.colorScheme.tertiaryContainer,
          child: Icon(
            isHostParticipant ? Icons.star : Icons.person,
            color: isHostParticipant
                ? theme.colorScheme.onPrimaryContainer
                : theme.colorScheme.onTertiaryContainer,
          ),
        ),
        title: Row(
          children: [
            Text(participant.deviceName ?? 'Unknown'),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: isHostParticipant
                    ? theme.colorScheme.primaryContainer
                    : theme.colorScheme.tertiaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                isHostParticipant ? 'Host' : 'Participant',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: isHostParticipant
                      ? theme.colorScheme.onPrimaryContainer
                      : theme.colorScheme.onTertiaryContainer,
                ),
              ),
            ),
          ],
        ),
        subtitle: Text(participant.deviceId),
        children: [
          if (!isHostParticipant && isHost) ...[
            const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Permissions',
                style: theme.textTheme.titleSmall,
              ),
            ),
            _buildPermissionTile(
              context,
              'Add to Queue',
              Icons.queue_music,
              participant.permissions.canAddToQueue,
              (v) => _updatePermissions(
                participant.permissions.copyWith(canAddToQueue: v),
              ),
            ),
            _buildPermissionTile(
              context,
              'View Library',
              Icons.library_music,
              participant.permissions.canViewLibrary,
              (v) => _updatePermissions(
                participant.permissions.copyWith(canViewLibrary: v),
              ),
            ),
            _buildPermissionTile(
              context,
              'View Playlists',
              Icons.playlist_play,
              participant.permissions.canViewPlaylists,
              (v) => _updatePermissions(
                participant.permissions.copyWith(canViewPlaylists: v),
              ),
            ),
            _buildPermissionTile(
              context,
              'Control Playback',
              Icons.play_arrow,
              participant.permissions.canControlPlayback,
              (v) => _updatePermissions(
                participant.permissions.copyWith(canControlPlayback: v),
              ),
            ),
            _buildPermissionTile(
              context,
              'Skip Tracks',
              Icons.skip_next,
              participant.permissions.canSkip,
              (v) => _updatePermissions(
                participant.permissions.copyWith(canSkip: v),
              ),
            ),
            _buildPermissionTile(
              context,
              'Seek',
              Icons.fast_forward,
              participant.permissions.canSeek,
              (v) => _updatePermissions(
                participant.permissions.copyWith(canSeek: v),
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (isHostParticipant)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('The host has full permissions.'),
            ),
        ],
      ),
    );
  }

  Widget _buildPermissionTile(
    BuildContext context,
    String title,
    IconData icon,
    bool value,
    void Function(bool) onChanged,
  ) {
    return SwitchListTile(
      dense: true,
      secondary: Icon(icon, size: 20),
      title: Text(title, style: Theme.of(context).textTheme.bodyMedium),
      value: value,
      onChanged: onChanged,
    );
  }

  void _updatePermissions(dynamic newPerms) {
    onPermissionsChanged(newPerms);
  }
}
