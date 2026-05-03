import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/display_mode.dart';
import '../../models/lyrics_mode.dart';
import '../../models/room/participant_permissions.dart';
import '../../models/room/playback_device_routing.dart';
import '../../viewmodels/room_view_model.dart';

/// Room settings sub-page — editable by host, read-only for participants.
class RoomSettingsView extends StatelessWidget {
  const RoomSettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<RoomViewModel>(
      builder: (context, roomVM, child) {
        final isHost = roomVM.role.name == 'host';
        final settings = roomVM.effectiveSettings;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Room Settings'),
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (!isHost)
                Card(
                  color: Theme.of(context).colorScheme.tertiaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Icon(
                          Icons.info_outline,
                          color: Theme.of(context)
                              .colorScheme
                              .onTertiaryContainer,
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Text(
                            'These settings are managed by the room host.',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              _buildPlaybackSection(context, roomVM, settings, isHost),
              const SizedBox(height: 24),
              if (isHost) _buildDeviceRoutingSection(context, roomVM, settings),
              if (isHost) const SizedBox(height: 24),
              if (isHost)
                _buildPermissionsSection(context, roomVM, settings),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPlaybackSection(
    BuildContext context,
    RoomViewModel roomVM,
    dynamic settings,
    bool isHost,
  ) {
    return _buildCard(
      context,
      title: 'Playback',
      icon: Icons.play_circle,
      children: [
        ListTile(
          leading: const Icon(Icons.lyrics),
          title: const Text('Lyrics Mode'),
          subtitle: Text(_lyricsModeLabel(settings.lyricsMode)),
          trailing: const Icon(Icons.chevron_right),
          onTap: isHost
              ? () => _showLyricsModeDialog(context, roomVM, settings)
              : null,
        ),
        ListTile(
          leading: const Icon(Icons.tv),
          title: const Text('Display Mode'),
          subtitle: Text(_displayModeLabel(settings.displayMode)),
          trailing: const Icon(Icons.chevron_right),
          onTap: isHost
              ? () => _showDisplayModeDialog(context, roomVM, settings)
              : null,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.mic),
          title: const Text('KTV Mode'),
          subtitle: const Text('Optimize display and lyrics for karaoke'),
          value: settings.ktvMode,
          onChanged: isHost
              ? (value) => roomVM.setKtvMode(value)
              : null,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.visibility_off),
          title: const Text('Hide Display Panel'),
          subtitle: const Text('Hide the video/image display area'),
          value: settings.hideDisplayPanel,
          onChanged: isHost
              ? (value) => roomVM.setHideDisplayPanel(value)
              : null,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.trending_up),
          title: const Text('Lyrics Progress'),
          subtitle: const Text('Simulate per-word fill progress on lyrics'),
          value: settings.enableLyricsProgress,
          onChanged: isHost
              ? (value) => roomVM.setEnableLyricsProgress(value)
              : null,
        ),
      ],
    );
  }

  Widget _buildDeviceRoutingSection(
    BuildContext context,
    RoomViewModel roomVM,
    dynamic settings,
  ) {
    final routing = settings.playbackDeviceRouting as PlaybackDeviceRouting;
    final modeLabel = switch (routing.mode) {
      PlaybackRoutingMode.hostOnly => 'Host Only',
      PlaybackRoutingMode.all => 'All Participants',
      PlaybackRoutingMode.custom => 'Custom Devices',
    };

    return _buildCard(
      context,
      title: 'Device Playback Routing',
      icon: Icons.speaker_group,
      children: [
        ListTile(
          leading: const Icon(Icons.router),
          title: const Text('Playback On'),
          subtitle: Text(modeLabel),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _showRoutingModeDialog(context, roomVM, routing),
        ),
      ],
    );
  }

  Widget _buildPermissionsSection(
    BuildContext context,
    RoomViewModel roomVM,
    dynamic settings,
  ) {
    final perms = settings.defaultParticipantPermissions
        as ParticipantPermissions;

    return _buildCard(
      context,
      title: 'Default Participant Permissions',
      icon: Icons.shield,
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.queue_music),
          title: const Text('Add to Queue'),
          subtitle: const Text('Allow participants to add songs to the queue'),
          value: perms.canAddToQueue,
          onChanged: (value) {
            roomVM.updateRoomSettings(
              roomVM.effectiveSettings.copyWith(
                defaultParticipantPermissions: perms.copyWith(
                  canAddToQueue: value,
                ),
              ),
            );
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.library_music),
          title: const Text('View Library'),
          subtitle: const Text('Allow participants to browse your library'),
          value: perms.canViewLibrary,
          onChanged: (value) {
            roomVM.updateRoomSettings(
              roomVM.effectiveSettings.copyWith(
                defaultParticipantPermissions: perms.copyWith(
                  canViewLibrary: value,
                ),
              ),
            );
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.playlist_play),
          title: const Text('View Playlists'),
          subtitle: const Text('Allow participants to browse your playlists'),
          value: perms.canViewPlaylists,
          onChanged: (value) {
            roomVM.updateRoomSettings(
              roomVM.effectiveSettings.copyWith(
                defaultParticipantPermissions: perms.copyWith(
                  canViewPlaylists: value,
                ),
              ),
            );
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.play_arrow),
          title: const Text('Control Playback'),
          subtitle: const Text('Allow play/pause control'),
          value: perms.canControlPlayback,
          onChanged: (value) {
            roomVM.updateRoomSettings(
              roomVM.effectiveSettings.copyWith(
                defaultParticipantPermissions: perms.copyWith(
                  canControlPlayback: value,
                ),
              ),
            );
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.skip_next),
          title: const Text('Skip Tracks'),
          subtitle: const Text('Allow skipping to next/previous'),
          value: perms.canSkip,
          onChanged: (value) {
            roomVM.updateRoomSettings(
              roomVM.effectiveSettings.copyWith(
                defaultParticipantPermissions: perms.copyWith(
                  canSkip: value,
                ),
              ),
            );
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.fast_forward),
          title: const Text('Seek'),
          subtitle: const Text('Allow seeking within tracks'),
          value: perms.canSeek,
          onChanged: (value) {
            roomVM.updateRoomSettings(
              roomVM.effectiveSettings.copyWith(
                defaultParticipantPermissions: perms.copyWith(
                  canSeek: value,
                ),
              ),
            );
          },
        ),
      ],
    );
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

  // Dialogs

  void _showLyricsModeDialog(
    BuildContext context,
    RoomViewModel roomVM,
    dynamic settings,
  ) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Lyrics Mode'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: LyricsMode.values.map((mode) {
            final isSelected = settings.lyricsMode == mode;
            return ListTile(
              leading: Icon(_lyricsModeIcon(mode)),
              title: Text(_lyricsModeLabel(mode)),
              trailing: isSelected ? const Icon(Icons.check) : null,
              selected: isSelected,
              onTap: () {
                roomVM.setLyricsMode(mode);
                Navigator.of(ctx).pop();
              },
            );
          }).toList(),
        ),
      ),
    );
  }

  void _showDisplayModeDialog(
    BuildContext context,
    RoomViewModel roomVM,
    dynamic settings,
  ) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Display Mode'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: DisplayMode.values.map((mode) {
            final isSelected = settings.displayMode == mode;
            return ListTile(
              leading: Icon(_displayModeIcon(mode)),
              title: Text(_displayModeLabel(mode)),
              trailing: isSelected ? const Icon(Icons.check) : null,
              selected: isSelected,
              onTap: () {
                roomVM.setDisplayMode(mode);
                Navigator.of(ctx).pop();
              },
            );
          }).toList(),
        ),
      ),
    );
  }

  void _showRoutingModeDialog(
    BuildContext context,
    RoomViewModel roomVM,
    PlaybackDeviceRouting routing,
  ) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Playback Device Routing'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: PlaybackRoutingMode.values.map((mode) {
            final isSelected = routing.mode == mode;
            final label = switch (mode) {
              PlaybackRoutingMode.hostOnly => 'Host Only',
              PlaybackRoutingMode.all => 'All Participants',
              PlaybackRoutingMode.custom => 'Custom Devices',
            };
            return ListTile(
              leading: Icon(_routingModeIcon(mode)),
              title: Text(label),
              trailing: isSelected ? const Icon(Icons.check) : null,
              selected: isSelected,
              onTap: () {
                roomVM.setPlaybackDeviceRouting(
                  routing.copyWith(mode: mode),
                );
                Navigator.of(ctx).pop();
              },
            );
          }).toList(),
        ),
      ),
    );
  }

  // Label helpers

  String _lyricsModeLabel(LyricsMode mode) {
    return switch (mode) {
      LyricsMode.off => 'Off',
      LyricsMode.screen => 'Screen',
      LyricsMode.floating => 'Floating',
      LyricsMode.rolling => 'Rolling',
    };
  }

  IconData _lyricsModeIcon(LyricsMode mode) {
    return switch (mode) {
      LyricsMode.off => Icons.lyrics_outlined,
      LyricsMode.screen => Icons.tv,
      LyricsMode.floating => Icons.picture_in_picture,
      LyricsMode.rolling => Icons.view_list,
    };
  }

  String _displayModeLabel(DisplayMode mode) {
    return switch (mode) {
      DisplayMode.enabled => 'Enabled',
      DisplayMode.imageOnly => 'Image Only',
      DisplayMode.disabled => 'Disabled',
      DisplayMode.hidden => 'Hidden',
    };
  }

  IconData _displayModeIcon(DisplayMode mode) {
    return switch (mode) {
      DisplayMode.enabled => Icons.videocam,
      DisplayMode.imageOnly => Icons.image,
      DisplayMode.disabled => Icons.block,
      DisplayMode.hidden => Icons.visibility_off,
    };
  }

  IconData _routingModeIcon(PlaybackRoutingMode mode) {
    return switch (mode) {
      PlaybackRoutingMode.hostOnly => Icons.person,
      PlaybackRoutingMode.all => Icons.groups,
      PlaybackRoutingMode.custom => Icons.tune,
    };
  }
}
