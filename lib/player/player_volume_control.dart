import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import '../i18n/translations.g.dart';
import '../sharing/room_view_model.dart';
import '../src/rust/api/cast_api.dart';
import 'cast_view_model.dart';
import 'player_view_model.dart';

/// Volume control shared between normal playback, room playback and casting.
///
/// While a cast session is active the slider drives the receiver's volume
/// (Rust `castSetVolume`). In a shared room the volume is a room setting:
/// guests mirror the host's value (their local player state is host-driven
/// and carries no volume), and host changes must reach the room store so
/// they broadcast to guests. Standalone (no sharing server running, not a
/// guest) keeps the local media-player path unchanged.
class PlayerVolumeControl extends ConsumerWidget {
  const PlayerVolumeControl({super.key, this.isHorizontal = false});

  /// Horizontal renders as a compact inline row (for the bottom bar).
  final bool isHorizontal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cast = ref.watch(castViewModelProvider);
    final playerState = ref.watch(playerViewModelProvider);
    // Watch the room VM state, not just the notifier: the notifier instance
    // never changes, so watching it can never rebuild this widget. Volume/
    // mute edits bump the room state after the settings write + broadcast
    // roundtrip, and on guests the local player never ticks to repaint us.
    ref.watch(roomViewModelProvider);
    final roomVM = ref.read(roomViewModelProvider.notifier);

    final castActive = cast.isActive;
    final castBusy =
        castActive &&
        (cast.phase == CastPhase.connecting ||
            cast.phase == CastPhase.connected ||
            cast.phase == CastPhase.loading);

    final inSharedRoom =
        roomVM.isGuest ||
        (roomVM.isHosting &&
            ref.read(sharingServerProvider).isRunning);
    final settings = roomVM.effectiveSettings;

    final castVolume = cast.snapshot?.volume ?? 1.0;
    final volume = castActive
        ? castVolume
        : (inSharedRoom
              ? settings.volume
              : playerState.currentState.volume);
    final muted = castActive
        ? castVolume <= 0
        : (inSharedRoom ? settings.muted : playerState.currentState.muted);

    Future<void> setVolume(double value) async {
      if (castActive) {
        await ref.read(castViewModelProvider.notifier).setVolume(value);
      } else if (inSharedRoom) {
        await roomVM.setVolume(value);
      } else {
        await ref.read(playerViewModelProvider.notifier).setVolume(value);
      }
    }

    Future<void> toggleMute() async {
      if (castActive) {
        await setVolume(muted ? 1.0 : 0.0);
      } else if (inSharedRoom) {
        await roomVM.setMuted(!muted);
      } else {
        await ref.read(playerViewModelProvider.notifier).setMuted(!muted);
      }
    }

    final muteButton = IconButton(
      icon: Icon(muted ? Icons.volume_off : Icons.volume_up),
      onPressed: castBusy ? null : toggleMute,
      tooltip: context.t.cast.mute,
      iconSize: 18,
      visualDensity: VisualDensity.compact,
    );

    // In narrow horizontal layouts keep just the mute toggle so the bottom
    // bar never overflows.
    if (isHorizontal && MediaQuery.of(context).size.width < 1000) {
      return muteButton;
    }

    final slider = SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 2,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
      ),
      child: Slider(
        value: muted ? 0.0 : volume.clamp(0.0, 1.0),
        onChanged: castBusy ? null : setVolume,
      ),
    );

    if (isHorizontal) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          muteButton,
          SizedBox(width: 100, child: slider),
        ],
      );
    }

    return Row(
      children: [
        muteButton,
        Expanded(child: slider),
      ],
    );
  }
}
