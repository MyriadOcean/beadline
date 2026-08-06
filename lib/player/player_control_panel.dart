import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import '../views/home_page.dart';
import 'cast_button.dart';
import 'player_compact_bar.dart';
import 'player_controls.dart';
import 'player_seek_bar.dart';
import 'player_settings_sheet.dart';
import 'player_song_info.dart';
import 'player_source_selector.dart';
import 'player_volume_control.dart';

/// Player control panel widget
/// Requirements: 12.2, 13.1
class PlayerControlPanel extends ConsumerWidget {
  const PlayerControlPanel({
    super.key,
    this.isHorizontal = false,
    this.onSongInfoTap,
  });
  final bool isHorizontal;

  /// Called when the user taps the song info area (title/artist/thumbnail).
  final VoidCallback? onSongInfoTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (isHorizontal) {
      return _buildHorizontalLayout(context);
    }
    return _buildVerticalLayout(context);
  }

  /// Horizontal layout for bottom bar
  Widget _buildHorizontalLayout(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 600;

    if (isMobile) {
      return PlayerCompactBar(onSongInfoTap: onSongInfoTap);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: PlayerSongInfo(
              variant: SongInfoVariant.compact,
              onTap: onSongInfoTap,
            ),
          ),
          const Expanded(
            flex: 3,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                PlayerControls(isHorizontal: true),
                PlayerSeekBar(isCompact: true),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                const SourceSelectionButton(),
                const PlayerSettingsButton(isHorizontal: true),
                const PlayerVolumeControl(isHorizontal: true),
                const CastButton(compact: true),
                _buildFullscreenButton(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Vertical layout for side panel
  Widget _buildVerticalLayout(BuildContext context) {
    return Card(
      margin: const EdgeInsets.all(8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const PlayerSongInfo(),
            const SizedBox(height: 16),
            const PlayerSeekBar(isCompact: false),
            const SizedBox(height: 16),
            const PlayerControls(),
            const SizedBox(height: 8),
            _buildSecondaryControls(context),
            const SizedBox(height: 8),
            const PlayerVolumeControl(),
          ],
        ),
      ),
    );
  }

  Widget _buildSecondaryControls(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        const SourceSelectionButton(),
        const PlayerSettingsButton(),
        const CastButton(compact: true),
        _buildFullscreenButton(context),
      ],
    );
  }

  Widget _buildFullscreenButton(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.fullscreen),
      onPressed: () {
        final homePageState = context.findAncestorStateOfType<HomePageState>();
        homePageState?.toggleFullscreen();
      },
      tooltip: context.t.player.fullscreen,
    );
  }
}
