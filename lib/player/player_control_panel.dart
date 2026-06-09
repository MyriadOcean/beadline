import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import '../views/home_page.dart';
import 'player_compact_bar.dart';
import 'player_controls.dart';
import 'player_engine.dart';
import 'player_seek_bar.dart';
import 'player_song_info.dart';
import 'player_source_selector.dart';
import 'player_view_model.dart';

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
      return _buildHorizontalLayout(context, ref);
    }
    return _buildVerticalLayout(context, ref);
  }

  /// Horizontal layout for bottom bar
  Widget _buildHorizontalLayout(BuildContext context, WidgetRef ref) {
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
                const DisplayModeButton(),
                _buildAudioModeButton(context, ref),
                const PlaybackModeButton(),
                const LyricsModeButton(),
                _buildFullscreenButton(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Vertical layout for side panel
  Widget _buildVerticalLayout(BuildContext context, WidgetRef ref) {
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
            _buildSecondaryControls(context, ref),
          ],
        ),
      ),
    );
  }

  Widget _buildSecondaryControls(BuildContext context, WidgetRef ref) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        const SourceSelectionButton(),
        const DisplayModeButton(),
        _buildAudioModeButton(context, ref),
        const PlaybackModeButton(),
        const LyricsModeButton(),
        _buildFullscreenButton(context),
      ],
    );
  }

  Widget _buildAudioModeButton(BuildContext context, WidgetRef ref) {
    final vm = ref.read(playerViewModelProvider.notifier);
    final audioMode = vm.audioMode;
    final isOriginal = audioMode == AudioMode.original;

    if (isHorizontal) {
      return IconButton(
        icon: Icon(isOriginal ? Icons.music_note : Icons.mic),
        onPressed: vm.toggleAudioMode,
        tooltip: isOriginal
            ? context.t.player.audioMode.original
            : context.t.player.audioMode.accompaniment,
        color: isOriginal
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.secondary,
      );
    }

    return TextButton.icon(
      icon: Icon(isOriginal ? Icons.music_note : Icons.mic),
      label: Text(isOriginal
          ? context.t.player.audioMode.original
          : context.t.player.audioMode.accompaniment),
      onPressed: vm.toggleAudioMode,
      style: TextButton.styleFrom(
        foregroundColor: isOriginal
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.secondary,
      ),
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
