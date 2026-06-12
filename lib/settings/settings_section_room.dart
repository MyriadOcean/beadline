import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../i18n/translations.g.dart';
import '../sharing/room_view_model.dart';
import 'settings_section_card.dart';
import 'settings_view_model.dart';

class SettingsSectionRoom extends ConsumerWidget {
  const SettingsSectionRoom({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roomNotifier = ref.read(roomViewModelProvider.notifier);
    ref.watch(roomViewModelProvider);
    final viewModel = ref.watch(settingsViewModelProvider);

    return Column(
      children: [
        _buildRoomSection(context, roomNotifier),
        const SizedBox(height: 24),
        _buildPlaybackSection(context, roomNotifier, viewModel, ref),
      ],
    );
  }

  Widget _buildRoomSection(
    BuildContext context,
    RoomNotifier roomVM,
  ) {
    final isHosting = roomVM.isHosting;
    final isGuest = roomVM.isGuest;
    final roomName = isGuest
        ? (roomVM.activeRoom.remoteHostName ?? 'Remote Room')
        : roomVM.myRoom.name;

    return buildSectionCard(
      context: context,
      title: 'Room',
      icon: Icons.meeting_room,
      children: [
        ListTile(
          leading: Icon(
            isGuest
                ? Icons.link
                : (isHosting ? Icons.share : Icons.home),
            color: isGuest || isHosting ? Colors.green : null,
          ),
          title: Text(roomName),
          subtitle: Text(
            isGuest
                ? context.t.room.connectedAsParticipant
                : (isHosting ? context.t.room.sharingOnLan : context.t.room.localPrivate),
          ),
          trailing: isGuest || isHosting
              ? Chip(
                  label: Text(
                    isGuest ? context.t.room.roleGuest : context.t.room.roleHost,
                    style: const TextStyle(fontSize: 11),
                  ),
                  backgroundColor: isGuest
                      ? Theme.of(context).colorScheme.tertiaryContainer
                      : Theme.of(context).colorScheme.primaryContainer,
                  visualDensity: VisualDensity.compact,
                )
              : null,
        ),
        const Divider(),
        if (!isGuest)
          SwitchListTile(
            secondary: Icon(
              Icons.share,
              color: isHosting ? Colors.green : null,
            ),
            title: Text(context.t.room.shareThisRoom),
            subtitle: Text(isHosting
                ? context.t.room.roomIsSharedOnLan
                : context.t.room.allowOthersToJoin),
            value: isHosting,
            onChanged: (v) {
              if (v) {
                roomVM.startSharing();
              } else {
                roomVM.stopSharing();
              }
            },
          ),
        ListTile(
          leading: const Icon(Icons.tune),
          title: Text(context.t.room.roomSettings),
          subtitle: Text(
            isGuest
                ? context.t.room.viewHostSettings
                : context.t.room.settingsSubtitle,
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () {
            context.push('/room-settings');
          },
        ),
        if (isHosting) ...[
          ListTile(
            leading: const Icon(Icons.people),
            title: Text(context.t.room.participants),
            subtitle: Text(
              context.t.room.participantsCount.replaceAll(
                '{count}',
                roomVM.activeRoom.participants.length.toString(),
              ),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              context.push('/room-participants');
            },
          ),
        ],
        ListTile(
          leading: const Icon(Icons.sensors),
          title: Text(context.t.room.joinRoom),
          subtitle: Text(
            isGuest
                ? context.t.room.currentlyConnectedLeave
                : context.t.room.connectLan,
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            if (isGuest) {
              roomVM.leaveRoom();
            } else {
              final joined =
                  await context.push<bool>('/room-join');
              if (joined == true && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      context.t.room.connectedTo.replaceAll(
                        '{name}',
                        roomVM.activeRoom.remoteHostName ?? 'Room',
                      ),
                    ),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            }
          },
        ),
        if (isHosting && roomVM.beadlineUrl != null)
          ListTile(
            leading: const Icon(Icons.link),
            title: SelectableText(roomVM.beadlineUrl!),
            subtitle: Text(context.t.room.shareUrl),
          ),
      ],
    );
  }

  Widget _buildPlaybackSection(
    BuildContext context,
    RoomNotifier roomVM,
    SettingsState viewModel,
    WidgetRef ref,
  ) {
    final isGuest = roomVM.isGuest;

    return buildSectionCard(
      context: context,
      title: 'Playback',
      icon: Icons.play_circle,
      children: [
        if (isGuest)
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: Text(context.t.room.playbackManaged),
          )
        else ...[
          SwitchListTile(
            secondary: const Icon(Icons.image),
            title: const Text('Thumbnail Background — Library'),
            subtitle: const Text('Show album art as background in library'),
            value: viewModel.useThumbnailBackgroundInLibrary,
            onChanged: (value) =>
                ref.read(settingsViewModelProvider.notifier).setUseThumbnailBackgroundInLibrary(value),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.queue_music),
            title: const Text('Thumbnail Background — Queue'),
            subtitle: const Text('Show album art as background in queue'),
            value: viewModel.useThumbnailBackgroundInQueue,
            onChanged: (value) =>
                ref.read(settingsViewModelProvider.notifier).setUseThumbnailBackgroundInQueue(value),
          ),
        ],
      ],
    );
  }
}
