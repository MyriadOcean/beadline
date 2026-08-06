import 'package:flutter/material.dart';
import '../core/snackbar_helper.dart';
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

  Widget _buildRoomSection(BuildContext context, RoomNotifier roomVM) {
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
            isGuest ? Icons.link : (isHosting ? Icons.share : Icons.home),
            color: isGuest || isHosting ? Colors.green : null,
          ),
          title: Text(roomName),
          subtitle: Text(
            isGuest
                ? context.t.room.connectedAsParticipant
                : (isHosting
                      ? context.t.room.sharingOnLan
                      : context.t.room.localPrivate),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isGuest || isHosting)
                Chip(
                  label: Text(
                    isGuest
                        ? context.t.room.roleGuest
                        : context.t.room.roleHost,
                    style: const TextStyle(fontSize: 11),
                  ),
                  backgroundColor: isGuest
                      ? Theme.of(context).colorScheme.tertiaryContainer
                      : Theme.of(context).colorScheme.primaryContainer,
                  visualDensity: VisualDensity.compact,
                ),
              // Rename is available whenever this device owns the room —
              // including the local (not sharing) state.
              if (!isGuest)
                IconButton(
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  tooltip: context.t.room.renameRoom,
                  onPressed: () => _renameRoom(context, roomVM),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        ),
        const Divider(),
        if (!isGuest) ...[
          SwitchListTile(
            secondary: Icon(
              Icons.share,
              color: isHosting ? Colors.green : null,
            ),
            title: Text(context.t.room.shareThisRoom),
            subtitle: Text(
              isHosting
                  ? context.t.room.roomIsSharedOnLan
                  : context.t.room.allowOthersToJoin,
            ),
            value: isHosting,
            onChanged: (v) {
              if (v) {
                roomVM.startSharing();
              } else {
                roomVM.stopSharing();
              }
            },
          ),
          const Divider(),
          ValueListenableBuilder<bool>(
            valueListenable: roomVM.accessCodeSet,
            builder: (context, hasCode, _) => ListTile(
              leading: Icon(
                hasCode ? Icons.lock : Icons.lock_open,
                color: hasCode ? Theme.of(context).colorScheme.primary : null,
              ),
              title: Text(context.t.room.accessCode),
              subtitle: Text(
                hasCode
                    ? context.t.room.accessCodeSet
                    : context.t.room.accessCodeNotSet,
              ),
              trailing: TextButton(
                onPressed: () => _editAccessCode(context, roomVM, hasCode),
                child: Text(
                  hasCode
                      ? context.t.room.accessCodeChange
                      : context.t.room.accessCodeSetAction,
                ),
              ),
            ),
          ),
        ],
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
        // Joining another room is only offered to local devices; while
        // hosting, the shared room is this device's own, and guests see a
        // Leave Room action instead of the join entry.
        if (!isHosting)
          ListTile(
            leading: Icon(
              isGuest ? Icons.logout : Icons.sensors,
            ),
            title: Text(
              isGuest
                  ? context.t.room.leaveRoom
                  : context.t.room.joinRoom,
            ),
            subtitle: Text(
              isGuest
                  ? context.t.room.connectedAsParticipant
                  : context.t.room.connectLan,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              if (isGuest) {
                roomVM.leaveRoom();
              } else {
                final joined = await context.push<bool>('/room-join');
                if (joined == true && context.mounted) {
                  safeSnackBar(
                    context,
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
      ],
    );
  }

  Future<void> _editAccessCode(
    BuildContext context,
    RoomNotifier roomVM,
    bool hasCode,
  ) async {
    final controller = TextEditingController();
    var obscure = true;
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(context.t.room.accessCode),
          content: TextField(
            controller: controller,
            obscureText: obscure,
            autofocus: true,
            decoration: InputDecoration(
              hintText: context.t.room.accessCodeHint,
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: Icon(
                  obscure ? Icons.visibility_off : Icons.visibility,
                  size: 18,
                ),
                onPressed: () =>
                    setDialogState(() => obscure = !obscure),
              ),
            ),
            onSubmitted: (v) => Navigator.pop(dialogContext, v),
          ),
          actions: [
            if (hasCode)
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, '__clear__'),
                child: Text(context.t.room.accessCodeClear),
              ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(context.t.common.cancel),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, controller.text),
              child: Text(
                hasCode
                    ? context.t.room.accessCodeChange
                    : context.t.room.accessCodeSetAction,
              ),
            ),
          ],
        ),
      ),
    );
    if (result == null || !context.mounted) return;
    if (result == '__clear__') {
      await roomVM.clearAccessCode();
      safeSnackBar(
        context,
        SnackBar(content: Text(context.t.room.accessCodeCleared)),
      );
    } else if (result.trim().isNotEmpty) {
      await roomVM.setAccessCode(result.trim());
      safeSnackBar(
        context,
        SnackBar(content: Text(context.t.room.accessCodeSaved)),
      );
    }
  }

  /// Rename this device's own room (shown only to hosts/local devices).
  Future<void> _renameRoom(BuildContext context, RoomNotifier roomVM) async {
    final controller = TextEditingController(text: roomVM.myRoom.name);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.t.room.renameRoom),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            hintText: context.t.room.renameRoomHint,
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.pop(dialogContext, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(context.t.common.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: Text(context.t.common.save),
          ),
        ],
      ),
    );
    if (result == null || !context.mounted) return;
    final name = result.trim();
    if (name.isEmpty || name == roomVM.myRoom.name) return;
    await roomVM.updateRoomName(name);
    safeSnackBar(
      context,
      SnackBar(content: Text(context.t.room.roomRenamed)),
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
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('No playback settings available'),
          ),
        ],
      ],
    );
  }
}
