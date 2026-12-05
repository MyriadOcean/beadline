import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import '../models/song_unit.dart';
import '../widgets/cached_thumbnail.dart';
import 'platform_media_player.dart';
import 'player_view_model.dart';

enum SongInfoVariant { compact, full, mobile }

class PlayerSongInfo extends ConsumerWidget {
  const PlayerSongInfo({
    super.key,
    this.variant = SongInfoVariant.full,
    this.onTap,
  });

  final SongInfoVariant variant;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerViewModelProvider);
    final vm = ref.read(playerViewModelProvider.notifier);
    final songUnit = state.currentState.currentUnit;
    final theme = Theme.of(context);

    Widget content;
    switch (variant) {
      case SongInfoVariant.compact:
        content = _buildCompactInfo(context, theme, vm, songUnit);
      case SongInfoVariant.full:
        content = _buildFullInfo(context, theme, songUnit);
      case SongInfoVariant.mobile:
        content = _buildMobileInfo(context, theme, songUnit);
    }

    if (onTap != null) {
      return _TappableSongInfo(
        enabled: songUnit != null,
        onTap: onTap,
        child: content,
      );
    }

    return content;
  }

  Widget _buildCompactInfo(
    BuildContext context,
    ThemeData theme,
    PlayerNotifier vm,
    SongUnit? songUnit,
  ) {
    final error = vm.error;
    final hasError = vm.status == PlaybackStatus.error;

    if (songUnit == null) {
      return Text(
        context.t.player.noSongPlaying,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }

    return Row(
      children: [
        CachedThumbnail(
          metadata: songUnit.metadata,
          width: 48,
          height: 48,
          borderRadius: BorderRadius.circular(4),
          placeholderIcon: hasError ? Icons.error_outline : Icons.music_note,
          placeholderColor: hasError
              ? theme.colorScheme.onErrorContainer
              : theme.colorScheme.onPrimaryContainer,
          placeholderBackgroundColor: hasError
              ? theme.colorScheme.errorContainer
              : theme.colorScheme.primaryContainer,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                songUnit.metadata.title,
                style: theme.textTheme.titleSmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (hasError && error != null)
                Text(
                  error,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                )
              else
                Text(
                  songUnit.metadata.artistDisplay,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFullInfo(
    BuildContext context,
    ThemeData theme,
    SongUnit? songUnit,
  ) {
    if (songUnit == null) {
      return Text(
        context.t.player.noSongPlaying,
        style: theme.textTheme.titleMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }

    return Column(
      children: [
        Text(
          songUnit.metadata.title,
          style: theme.textTheme.titleMedium,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        Text(
          songUnit.metadata.artistDisplay,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  Widget _buildMobileInfo(
    BuildContext context,
    ThemeData theme,
    SongUnit? songUnit,
  ) {
    if (songUnit == null) {
      return Text(
        context.t.library.noSong,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          songUnit.metadata.title,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w500,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        Text(
          songUnit.metadata.artistDisplay,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

class _TappableSongInfo extends StatefulWidget {
  const _TappableSongInfo({
    required this.child,
    required this.enabled,
    this.onTap,
  });
  final Widget child;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  State<_TappableSongInfo> createState() => _TappableSongInfoState();
}

class _TappableSongInfoState extends State<_TappableSongInfo> {
  bool _pressed = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MouseRegion(
      cursor: widget.enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.enabled
            ? (_) => setState(() => _pressed = true)
            : null,
        onTapUp: widget.enabled
            ? (_) {
                setState(() => _pressed = false);
                widget.onTap?.call();
              }
            : null,
        onTapCancel: () => setState(() => _pressed = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: _pressed
                ? theme.colorScheme.onSurface.withValues(alpha: 0.08)
                : _hovered && widget.enabled
                ? theme.colorScheme.onSurface.withValues(alpha: 0.04)
                : Colors.transparent,
          ),
          transform: _pressed
              ? (Matrix4.identity()..scale(0.97))
              : Matrix4.identity(),
          transformAlignment: Alignment.center,
          child: widget.child,
        ),
      ),
    );
  }
}
