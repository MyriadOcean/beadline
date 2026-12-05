import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import '../room/room_content.dart';
import '../room/room_content_cache.dart';
import '../room/room_extensions.dart';
import '../src/rust/api/sharing_api.dart';
import 'room_view_model.dart';

/// View for managing room participants (host only).
class ParticipantListView extends ConsumerWidget {
  const ParticipantListView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Watch the room VM state: permission edits and roster changes bump it,
    // and this list must rebuild on those bumps to reflect the (already
    // fresh) active-room cache. The notifier instance never changes, so
    // reading it alone would leave the switches stale after a click.
    ref.watch(roomViewModelProvider);
    final roomNotifier = ref.read(roomViewModelProvider.notifier);
    final participants = roomNotifier.activeRoom.participants;
    final isHost = roomNotifier.role == RoomRole.host;
    final guestContentPolicy =
        roomNotifier.effectiveSettings.guestContentPolicy;
    final providersByDevice = {
      for (final provider in ref.watch(roomContentProvider).providers)
        provider.deviceId: provider,
    };

    return Scaffold(
      appBar: AppBar(title: Text(context.t.room.participants)),
      body: participants.isEmpty
          ? const Center(child: Text('No participants connected.'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: participants.map((p) {
                return _ParticipantTile(
                  participant: p,
                  isHost: isHost,
                  guestContentPolicy: guestContentPolicy,
                  provider: providersByDevice[p.deviceId],
                  onPermissionsChanged: (perms) {
                    roomNotifier.updateParticipantPermissions(
                      p.deviceId,
                      perms,
                    );
                  },
                );
              }).toList(),
            ),
    );
  }
}

class _ParticipantTile extends StatelessWidget {
  const _ParticipantTile({
    required this.participant,
    required this.isHost,
    required this.guestContentPolicy,
    required this.onPermissionsChanged,
    this.provider,
  });

  final RoomParticipant participant;
  final bool isHost;
  final GuestContentPolicy guestContentPolicy;
  final RoomProvider? provider;
  final void Function(ParticipantPermissions) onPermissionsChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = context.t;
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
            Text(participant.deviceName),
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
                isHostParticipant ? t.room.roleHost : t.room.roleGuest,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: isHostParticipant
                      ? theme.colorScheme.onPrimaryContainer
                      : theme.colorScheme.onTertiaryContainer,
                ),
              ),
            ),
            if (provider != null) ...[
              const SizedBox(width: 8),
              Chip(
                label: Text(
                  t.room.permProvideLibrary,
                  style: const TextStyle(fontSize: 11),
                ),
                backgroundColor: theme.colorScheme.secondaryContainer,
                visualDensity: VisualDensity.compact,
              ),
            ],
          ],
        ),
        subtitle: Text(participant.deviceId),
        children: [
          if (!isHostParticipant && isHost) ...[
            const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                t.room.permissions,
                style: theme.textTheme.titleSmall,
              ),
            ),
            _buildPermissionTile(
              context,
              t.room.permAddToQueue,
              Icons.queue_music,
              participant.permissions.canAddToQueue,
              (v) => _updatePermissions(
                participant.permissions.copyWith(canAddToQueue: v),
              ),
            ),
            _buildPermissionTile(
              context,
              t.room.permViewLibrary,
              Icons.library_music,
              participant.permissions.canViewLibrary,
              (v) => _updatePermissions(
                participant.permissions.copyWith(canViewLibrary: v),
              ),
            ),
            _buildPermissionTile(
              context,
              t.room.permViewPlaylists,
              Icons.playlist_play,
              participant.permissions.canViewPlaylists,
              (v) => _updatePermissions(
                participant.permissions.copyWith(canViewPlaylists: v),
              ),
            ),
            _buildPermissionTile(
              context,
              t.room.permControlPlayback,
              Icons.play_arrow,
              participant.permissions.canControlPlayback,
              (v) => _updatePermissions(
                participant.permissions.copyWith(canControlPlayback: v),
              ),
            ),
            _buildPermissionTile(
              context,
              t.room.permSkip,
              Icons.skip_next,
              participant.permissions.canSkip,
              (v) => _updatePermissions(
                participant.permissions.copyWith(canSkip: v),
              ),
            ),
            _buildPermissionTile(
              context,
              t.room.permSeek,
              Icons.fast_forward,
              participant.permissions.canSeek,
              (v) => _updatePermissions(
                participant.permissions.copyWith(canSeek: v),
              ),
            ),
            _buildPermissionTile(
              context,
              'Remove from Queue',
              Icons.remove_circle_outline,
              participant.permissions.canRemoveFromQueue,
              (v) => _updatePermissions(
                participant.permissions.copyWith(canRemoveFromQueue: v),
              ),
            ),
            _buildPermissionTile(
              context,
              'Rearrange Queue',
              Icons.drag_indicator,
              participant.permissions.canRearrangeQueue,
              (v) => _updatePermissions(
                participant.permissions.copyWith(canRearrangeQueue: v),
              ),
            ),
            _buildPermissionTile(
              context,
              'Shuffle Queue',
              Icons.shuffle,
              participant.permissions.canShuffleQueue,
              (v) => _updatePermissions(
                participant.permissions.copyWith(canShuffleQueue: v),
              ),
            ),
            _buildPermissionTile(
              context,
              'Remove After Play',
              Icons.playlist_remove,
              participant.permissions.canUseRemoveAfterPlay,
              (v) => _updatePermissions(
                participant.permissions.copyWith(canUseRemoveAfterPlay: v),
              ),
            ),
            if (guestContentPolicy == GuestContentPolicy.custom)
              _buildPermissionTile(
                context,
                t.room.permProvideLibrary,
                Icons.library_add,
                participant.permissions.canProvideLibrary,
                (v) => _updatePermissions(
                  participant.permissions.copyWith(canProvideLibrary: v),
                ),
              ),
            const SizedBox(height: 8),
          ],
          if (isHostParticipant)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(t.room.hostFullPerm),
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

  void _updatePermissions(ParticipantPermissions newPerms) {
    onPermissionsChanged(newPerms);
  }
}
