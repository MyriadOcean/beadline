import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import '../models/lyric_font.dart';
import '../room/room_extensions.dart';
import '../src/rust/api/sharing_api.dart';
import 'room_view_model.dart';

/// Room settings sub-page - editable by host, read-only for participants.
class RoomSettingsView extends ConsumerWidget {
  const RoomSettingsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roomVM = ref.watch(roomViewModelProvider);
    final roomNotifier = ref.read(roomViewModelProvider.notifier);
    final isHost = roomNotifier.role.name == 'host';
    final settings = roomNotifier.effectiveSettings;

    return Scaffold(
      appBar: AppBar(title: Text(context.t.room.roomSettings)),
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
                      color: Theme.of(context).colorScheme.onTertiaryContainer,
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(context.t.room.playbackManaged)),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          _buildPlaybackSection(
            context,
            roomVM,
            roomNotifier,
            settings,
            isHost,
          ),
          const SizedBox(height: 24),
          if (isHost)
            _buildDeviceRoutingSection(context, roomVM, roomNotifier, settings),
          if (isHost) const SizedBox(height: 24),
          if (isHost)
            _buildPermissionsSection(context, roomVM, roomNotifier, settings),
          if (isHost) const SizedBox(height: 24),
          if (isHost)
            _buildGuestContentSection(context, roomNotifier, settings),
        ],
      ),
    );
  }

  Widget _buildGuestContentSection(
    BuildContext context,
    RoomNotifier roomNotifier,
    RoomSettings settings,
  ) {
    void select(GuestContentPolicy policy) {
      roomNotifier.setGuestContentPolicy(policy);
    }

    return _buildCard(
      context,
      title: context.t.room.guestLibraries,
      icon: Icons.library_add,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            context.t.room.guestLibrariesDesc,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        RadioListTile<GuestContentPolicy>(
          secondary: const Icon(Icons.block),
          title: Text(context.t.room.guestPolicyDisabled),
          value: GuestContentPolicy.disabled,
          groupValue: settings.guestContentPolicy,
          onChanged: (value) {
            if (value != null) select(value);
          },
        ),
        RadioListTile<GuestContentPolicy>(
          secondary: const Icon(Icons.groups),
          title: Text(context.t.room.guestPolicyEnabled),
          value: GuestContentPolicy.enabled,
          groupValue: settings.guestContentPolicy,
          onChanged: (value) {
            if (value != null) select(value);
          },
        ),
        RadioListTile<GuestContentPolicy>(
          secondary: const Icon(Icons.person_add_alt),
          title: Text(context.t.room.guestPolicyCustom),
          subtitle: Text(context.t.room.guestPolicyCustomDesc),
          value: GuestContentPolicy.custom,
          groupValue: settings.guestContentPolicy,
          onChanged: (value) {
            if (value != null) select(value);
          },
        ),
      ],
    );
  }

  Widget _buildPlaybackSection(
    BuildContext context,
    RoomState roomVM,
    RoomNotifier roomNotifier,
    RoomSettings settings,
    bool isHost,
  ) {
    return _buildCard(
      context,
      title: context.t.room.playbackSection,
      icon: Icons.play_circle,
      children: [
        ListTile(
          leading: const Icon(Icons.lyrics),
          title: Text(context.t.room.lyricsMode),
          subtitle: Text(_lyricsModeLabel(context, settings.lyricsMode)),
          trailing: const Icon(Icons.chevron_right),
          onTap: isHost
              ? () => _showLyricsModeDialog(context, roomNotifier, settings)
              : null,
        ),
        ListTile(
          leading: const Icon(Icons.font_download),
          title: Text(context.t.room.lyricFont),
          subtitle: Text(resolveLyricFontFamily(settings.lyricFontFamily)),
          trailing: const Icon(Icons.chevron_right),
          onTap: isHost
              ? () => _showLyricFontDialog(context, roomNotifier, settings)
              : null,
        ),
        ListTile(
          leading: const Icon(Icons.tv),
          title: Text(context.t.room.displayMode),
          subtitle: Text(_displayModeLabel(context, settings.displayMode)),
          trailing: const Icon(Icons.chevron_right),
          onTap: isHost
              ? () => _showDisplayModeDialog(context, roomNotifier, settings)
              : null,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.trending_up),
          title: Text(context.t.room.lyricsProgress),
          subtitle: Text(context.t.room.lyricsProgressDesc),
          value: settings.enableLyricsProgress,
          onChanged: isHost
              ? (value) => roomNotifier.setEnableLyricsProgress(value)
              : null,
        ),
        ListTile(
          leading: const Icon(Icons.circle),
          title: Text(context.t.room.countdownDotSize),
          subtitle: Text('${settings.countdownDotSize.round()} px'),
          trailing: const Icon(Icons.chevron_right),
          onTap: isHost
              ? () =>
                    _showCountdownDotSizeDialog(context, roomNotifier, settings)
              : null,
        ),
        ListTile(
          leading: const Icon(Icons.timer),
          title: Text(context.t.room.countdownThreshold),
          subtitle: Text('${settings.countdownThreshold} s'),
          trailing: const Icon(Icons.chevron_right),
          onTap: isHost
              ? () => _showCountdownThresholdDialog(
                  context,
                  roomNotifier,
                  settings,
                )
              : null,
        ),
        ListTile(
          leading: const Icon(Icons.hourglass_bottom),
          title: Text(context.t.room.countdownDisplaySeconds),
          subtitle: Text('${settings.countdownDisplaySeconds} s'),
          trailing: const Icon(Icons.chevron_right),
          onTap: isHost
              ? () => _showCountdownDisplaySecondsDialog(
                  context,
                  roomNotifier,
                  settings,
                )
              : null,
        ),
        ListTile(
          leading: const Icon(Icons.skip_next),
          title: Text(context.t.room.nextLyricPreviewThreshold),
          subtitle: Text('${settings.nextLyricPreviewThreshold} s'),
          trailing: const Icon(Icons.chevron_right),
          onTap: isHost
              ? () => _showNextLyricPreviewThresholdDialog(
                  context,
                  roomNotifier,
                  settings,
                )
              : null,
        ),
        ListTile(
          leading: const Icon(Icons.timelapse),
          title: Text(context.t.room.lyricFadeDelay),
          subtitle: Text('${settings.lyricFadeDelay} s'),
          trailing: const Icon(Icons.chevron_right),
          onTap: isHost
              ? () => _showLyricFadeDelayDialog(context, roomNotifier, settings)
              : null,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.skip_next),
          title: Text(context.t.room.skipIntro),
          subtitle: Text(context.t.room.skipIntroDesc),
          value: settings.skipIntro,
          onChanged: isHost ? (v) => roomNotifier.setSkipIntro(v) : null,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.fast_forward),
          title: Text(context.t.room.skipBridge),
          subtitle: Text(context.t.room.skipBridgeDesc),
          value: settings.skipBridge,
          onChanged: isHost ? (v) => roomNotifier.setSkipBridge(v) : null,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.skip_previous),
          title: Text(context.t.room.skipOutro),
          subtitle: Text(context.t.room.skipOutroDesc),
          value: settings.skipOutro,
          onChanged: isHost ? (v) => roomNotifier.setSkipOutro(v) : null,
        ),
        ListTile(
          leading: const Icon(Icons.timer),
          title: Text(context.t.room.breakKeepBeginning),
          subtitle: Text('${settings.breakKeepBeginning} s'),
          trailing: const Icon(Icons.chevron_right),
          onTap: isHost
              ? () => _showBreakKeepBeginningDialog(
                  context,
                  roomNotifier,
                  settings,
                )
              : null,
        ),
        ListTile(
          leading: const Icon(Icons.timer_off),
          title: Text(context.t.room.breakKeepEnd),
          subtitle: Text('${settings.breakKeepEnd} s'),
          trailing: const Icon(Icons.chevron_right),
          onTap: isHost
              ? () => _showBreakKeepEndDialog(context, roomNotifier, settings)
              : null,
        ),
      ],
    );
  }

  Widget _buildDeviceRoutingSection(
    BuildContext context,
    RoomState roomVM,
    RoomNotifier roomNotifier,
    RoomSettings settings,
  ) {
    final routing = settings.playbackDeviceRouting;
    final modeLabel = switch (routing.mode) {
      PlaybackRoutingMode.hostOnly => context.t.room.routingHostOnly,
      PlaybackRoutingMode.all => context.t.room.routingAll,
      PlaybackRoutingMode.custom => context.t.room.routingCustom,
    };

    return _buildCard(
      context,
      title: context.t.room.deviceRouting,
      icon: Icons.speaker_group,
      children: [
        ListTile(
          leading: const Icon(Icons.router),
          title: Text(context.t.room.playbackOn),
          subtitle: Text(modeLabel),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _showRoutingModeDialog(context, roomNotifier, routing),
        ),
      ],
    );
  }

  Widget _buildPermissionsSection(
    BuildContext context,
    RoomState roomVM,
    RoomNotifier roomNotifier,
    RoomSettings settings,
  ) {
    final perms = settings.defaultParticipantPermissions;

    return _buildCard(
      context,
      title: context.t.room.defaultPermissions,
      icon: Icons.shield,
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.queue_music),
          title: Text(context.t.room.permAddToQueue),
          subtitle: Text(context.t.room.permAddToQueueDesc),
          value: perms.canAddToQueue,
          onChanged: (value) {
            roomNotifier.updateRoomSettings(
              roomNotifier.effectiveSettings.copyWith(
                defaultParticipantPermissions: perms.copyWith(
                  canAddToQueue: value,
                ),
              ),
            );
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.library_music),
          title: Text(context.t.room.permViewLibrary),
          subtitle: Text(context.t.room.permViewLibraryDesc),
          value: perms.canViewLibrary,
          onChanged: (value) {
            roomNotifier.updateRoomSettings(
              roomNotifier.effectiveSettings.copyWith(
                defaultParticipantPermissions: perms.copyWith(
                  canViewLibrary: value,
                ),
              ),
            );
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.playlist_play),
          title: Text(context.t.room.permViewPlaylists),
          subtitle: Text(context.t.room.permViewPlaylistsDesc),
          value: perms.canViewPlaylists,
          onChanged: (value) {
            roomNotifier.updateRoomSettings(
              roomNotifier.effectiveSettings.copyWith(
                defaultParticipantPermissions: perms.copyWith(
                  canViewPlaylists: value,
                ),
              ),
            );
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.play_arrow),
          title: Text(context.t.room.permControlPlayback),
          subtitle: Text(context.t.room.permControlPlaybackDesc),
          value: perms.canControlPlayback,
          onChanged: (value) {
            roomNotifier.updateRoomSettings(
              roomNotifier.effectiveSettings.copyWith(
                defaultParticipantPermissions: perms.copyWith(
                  canControlPlayback: value,
                ),
              ),
            );
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.skip_next),
          title: Text(context.t.room.permSkip),
          subtitle: Text(context.t.room.permSkipDesc),
          value: perms.canSkip,
          onChanged: (value) {
            roomNotifier.updateRoomSettings(
              roomNotifier.effectiveSettings.copyWith(
                defaultParticipantPermissions: perms.copyWith(canSkip: value),
              ),
            );
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.fast_forward),
          title: Text(context.t.room.permSeek),
          subtitle: Text(context.t.room.permSeekDesc),
          value: perms.canSeek,
          onChanged: (value) {
            roomNotifier.updateRoomSettings(
              roomNotifier.effectiveSettings.copyWith(
                defaultParticipantPermissions: perms.copyWith(canSeek: value),
              ),
            );
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.remove_circle_outline),
          title: const Text('Remove from Queue'),
          subtitle: const Text(
            'Allow participants to remove items from the queue',
          ),
          value: perms.canRemoveFromQueue,
          onChanged: (value) {
            roomNotifier.updateRoomSettings(
              roomNotifier.effectiveSettings.copyWith(
                defaultParticipantPermissions: perms.copyWith(
                  canRemoveFromQueue: value,
                ),
              ),
            );
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.drag_indicator),
          title: const Text('Rearrange Queue'),
          subtitle: const Text('Allow participants to reorder queue items'),
          value: perms.canRearrangeQueue,
          onChanged: (value) {
            roomNotifier.updateRoomSettings(
              roomNotifier.effectiveSettings.copyWith(
                defaultParticipantPermissions: perms.copyWith(
                  canRearrangeQueue: value,
                ),
              ),
            );
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.shuffle),
          title: const Text('Shuffle Queue'),
          subtitle: const Text('Allow participants to shuffle the queue'),
          value: perms.canShuffleQueue,
          onChanged: (value) {
            roomNotifier.updateRoomSettings(
              roomNotifier.effectiveSettings.copyWith(
                defaultParticipantPermissions: perms.copyWith(
                  canShuffleQueue: value,
                ),
              ),
            );
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.playlist_remove),
          title: const Text('Remove After Play'),
          subtitle: const Text(
            'Allow participants to toggle remove-after-play',
          ),
          value: perms.canUseRemoveAfterPlay,
          onChanged: (value) {
            roomNotifier.updateRoomSettings(
              roomNotifier.effectiveSettings.copyWith(
                defaultParticipantPermissions: perms.copyWith(
                  canUseRemoveAfterPlay: value,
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

  void _showLyricsModeDialog(
    BuildContext context,
    RoomNotifier roomVM,
    RoomSettings settings,
  ) {
    showDialog<bool?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.t.room.lyricsMode),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: LyricsMode.values.map((mode) {
            final isSelected = settings.lyricsMode == mode;
            return ListTile(
              leading: Icon(_lyricsModeIcon(mode)),
              title: Text(_lyricsModeLabel(ctx, mode)),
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

  /// Pick the lyric-layer typeface.
  ///
  /// Only bundled families are offered: the cast renderer is handed the very
  /// file the widgets draw with, so a family that is not shipped would leave
  /// the picture unable to match the screen — requirement 1 would fail on the
  /// typeface alone.
  void _showLyricFontDialog(
    BuildContext context,
    RoomNotifier roomVM,
    RoomSettings settings,
  ) {
    showDialog<bool?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.t.room.lyricFont),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: kLyricFontFamilies.map((family) {
            final isSelected =
                resolveLyricFontFamily(settings.lyricFontFamily) == family;
            // Rendered in the family it selects so the row shows what it does.
            return ListTile(
              leading: const Icon(Icons.font_download),
              title: Text(family, style: TextStyle(fontFamily: family)),
              trailing: isSelected ? const Icon(Icons.check) : null,
              selected: isSelected,
              onTap: () {
                roomVM.setLyricFontFamily(family);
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
    RoomNotifier roomVM,
    RoomSettings settings,
  ) {
    showDialog<bool?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.t.room.displayMode),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: DisplayMode.values
              .where((m) => m != DisplayMode.hidden)
              .map((mode) {
                final isSelected = settings.displayMode == mode;
                return ListTile(
                  leading: Icon(_displayModeIcon(mode)),
                  title: Text(_displayModeLabel(ctx, mode)),
                  trailing: isSelected ? const Icon(Icons.check) : null,
                  selected: isSelected,
                  onTap: () {
                    roomVM.setDisplayMode(mode);
                    Navigator.of(ctx).pop();
                  },
                );
              })
              .toList(),
        ),
      ),
    );
  }

  void _showRoutingModeDialog(
    BuildContext context,
    RoomNotifier roomVM,
    PlaybackDeviceRouting routing,
  ) {
    showDialog<bool?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.t.room.deviceRouting),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: PlaybackRoutingMode.values.map((mode) {
            final isSelected = routing.mode == mode;
            final label = switch (mode) {
              PlaybackRoutingMode.hostOnly => context.t.room.routingHostOnly,
              PlaybackRoutingMode.all => context.t.room.routingAll,
              PlaybackRoutingMode.custom => context.t.room.routingCustom,
            };
            return ListTile(
              leading: Icon(_routingModeIcon(mode)),
              title: Text(label),
              trailing: isSelected ? const Icon(Icons.check) : null,
              selected: isSelected,
              onTap: () {
                roomVM.setPlaybackDeviceRouting(routing.copyWith(mode: mode));
                Navigator.of(ctx).pop();
              },
            );
          }).toList(),
        ),
      ),
    );
  }

  String _lyricsModeLabel(BuildContext context, LyricsMode mode) {
    return switch (mode) {
      LyricsMode.off => context.t.player.lyricsMode.off,
      LyricsMode.screen => context.t.player.lyricsMode.screen,
      LyricsMode.floating => context.t.player.lyricsMode.floating,
      LyricsMode.rolling => context.t.player.lyricsMode.rolling,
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

  String _displayModeLabel(BuildContext context, DisplayMode mode) {
    return switch (mode) {
      DisplayMode.enabled => context.t.player.displayMode.enabled,
      DisplayMode.imageOnly => context.t.player.displayMode.imageOnly,
      DisplayMode.disabled => context.t.player.displayMode.disabled,
      DisplayMode.hidden => context.t.player.displayMode.hidden,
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

  void _showCountdownDotSizeDialog(
    BuildContext context,
    RoomNotifier roomNotifier,
    RoomSettings settings,
  ) {
    var currentSize = settings.countdownDotSize.toDouble();
    showDialog<bool?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(context.t.room.countdownDotSize),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${currentSize.round()} px'),
              Slider(
                value: currentSize,
                min: 8,
                max: 48,
                divisions: 10,
                onChanged: (v) => setDialogState(() => currentSize = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(context.t.common.cancel),
            ),
            FilledButton(
              onPressed: () {
                roomNotifier.setCountdownDotSize(currentSize);
                Navigator.of(ctx).pop();
              },
              child: Text(context.t.common.ok),
            ),
          ],
        ),
      ),
    );
  }

  void _showCountdownThresholdDialog(
    BuildContext context,
    RoomNotifier roomNotifier,
    RoomSettings settings,
  ) {
    var current = settings.countdownThreshold;
    showDialog<bool?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(context.t.room.countdownThreshold),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$current s'),
              Slider(
                value: current.toDouble(),
                min: 3,
                max: 30,
                divisions: 27,
                onChanged: (v) => setDialogState(() => current = v.round()),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(context.t.common.cancel),
            ),
            FilledButton(
              onPressed: () {
                roomNotifier.setCountdownThreshold(current);
                Navigator.of(ctx).pop();
              },
              child: Text(context.t.common.ok),
            ),
          ],
        ),
      ),
    );
  }

  void _showCountdownDisplaySecondsDialog(
    BuildContext context,
    RoomNotifier roomNotifier,
    RoomSettings settings,
  ) {
    var current = settings.countdownDisplaySeconds;
    showDialog<bool?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(context.t.room.countdownDisplaySeconds),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$current s'),
              Slider(
                value: current.toDouble(),
                min: 1,
                max: 15,
                divisions: 14,
                onChanged: (v) => setDialogState(() => current = v.round()),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(context.t.common.cancel),
            ),
            FilledButton(
              onPressed: () {
                roomNotifier.setCountdownDisplaySeconds(current);
                Navigator.of(ctx).pop();
              },
              child: Text(context.t.common.ok),
            ),
          ],
        ),
      ),
    );
  }

  void _showNextLyricPreviewThresholdDialog(
    BuildContext context,
    RoomNotifier roomNotifier,
    RoomSettings settings,
  ) {
    var current = settings.nextLyricPreviewThreshold;
    showDialog<bool?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(context.t.room.nextLyricPreviewThreshold),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$current s'),
              Slider(
                value: current.toDouble(),
                min: 3,
                max: 30,
                divisions: 27,
                onChanged: (v) => setDialogState(() => current = v.round()),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(context.t.common.cancel),
            ),
            FilledButton(
              onPressed: () {
                roomNotifier.setNextLyricPreviewThreshold(current);
                Navigator.of(ctx).pop();
              },
              child: Text(context.t.common.ok),
            ),
          ],
        ),
      ),
    );
  }

  void _showBreakKeepBeginningDialog(
    BuildContext context,
    RoomNotifier roomNotifier,
    RoomSettings settings,
  ) {
    var current = settings.breakKeepBeginning;
    showDialog<bool?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(context.t.room.breakKeepBeginning),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$current s'),
              Slider(
                value: current.toDouble(),
                max: 10,
                divisions: 10,
                onChanged: (v) => setDialogState(() => current = v.round()),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(context.t.common.cancel),
            ),
            FilledButton(
              onPressed: () {
                roomNotifier.setBreakKeepBeginning(current);
                Navigator.of(ctx).pop();
              },
              child: Text(context.t.common.ok),
            ),
          ],
        ),
      ),
    );
  }

  void _showBreakKeepEndDialog(
    BuildContext context,
    RoomNotifier roomNotifier,
    RoomSettings settings,
  ) {
    var current = settings.breakKeepEnd;
    showDialog<bool?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(context.t.room.breakKeepEnd),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$current s'),
              Slider(
                value: current.toDouble(),
                max: 10,
                divisions: 10,
                onChanged: (v) => setDialogState(() => current = v.round()),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(context.t.common.cancel),
            ),
            FilledButton(
              onPressed: () {
                roomNotifier.setBreakKeepEnd(current);
                Navigator.of(ctx).pop();
              },
              child: Text(context.t.common.ok),
            ),
          ],
        ),
      ),
    );
  }

  void _showLyricFadeDelayDialog(
    BuildContext context,
    RoomNotifier roomNotifier,
    RoomSettings settings,
  ) {
    var current = settings.lyricFadeDelay;
    showDialog<bool?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(context.t.room.lyricFadeDelay),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$current s'),
              Slider(
                value: current.toDouble(),
                min: 1,
                max: 10,
                divisions: 9,
                onChanged: (v) => setDialogState(() => current = v.round()),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(context.t.common.cancel),
            ),
            FilledButton(
              onPressed: () {
                roomNotifier.setLyricFadeDelay(current);
                Navigator.of(ctx).pop();
              },
              child: Text(context.t.common.ok),
            ),
          ],
        ),
      ),
    );
  }
}
