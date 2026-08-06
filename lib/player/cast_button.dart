import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import '../room/room_state.dart';
import '../sharing/room_view_model.dart';
import '../src/rust/api/cast_api.dart';
import 'cast_view_model.dart';

/// Cast (Chromecast / Google TV) button + device picker + mini remote.
///
/// Pure UI shell: all protocol logic lives in Rust via `CastNotifier`.
class CastButton extends ConsumerWidget {
  const CastButton({super.key, this.compact = false});

  /// Compact renders as a bare IconButton (for narrow layouts).
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Guests don't own playback: casting is a host responsibility, so the
    // entry point is hidden entirely (the host drives the room + cast).
    // Watch the room view-model state (not the notifier object): the
    // notifier instance never changes, so watching it would NOT rebuild
    // the button when a guest joins — the stale button would linger until
    // some unrelated rebuild. Role itself is read from the Rust cache
    // (`isGuest` top-level getter), kept reactive by the state watch.
    ref.watch(roomViewModelProvider);
    if (isGuest) {
      return const SizedBox.shrink();
    }

    final vm = ref.watch(castViewModelProvider);
    final isActive = vm.isActive;
    final connecting = vm.phase == CastPhase.connecting;

    final color = isActive
        ? Theme.of(context).colorScheme.primary
        : connecting
        ? Theme.of(context).colorScheme.tertiary
        : Theme.of(context).colorScheme.onSurfaceVariant;

    // While connecting the button is inert: no ink flash, just a spinner and
    // status label. The sheet is not reachable again until the session
    // settles (or fails), which is surfaced through the button itself.
    final onPressed = connecting ? null : () => _openCastSheet(context, ref);

    final icon = connecting
        ? SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: color),
          )
        : Icon(isActive ? Icons.cast_connected : Icons.cast, color: color);

    if (compact) {
      return IconButton(
        icon: icon,
        tooltip: context.t.cast.castToTv,
        onPressed: onPressed,
      );
    }

    return TextButton.icon(
      icon: icon,
      label: Text(
        isActive
            ? (vm.deviceName ?? context.t.cast.casting)
            : connecting
            ? context.t.cast.connecting
            : context.t.cast.cast,
      ),
      onPressed: onPressed,
      style: TextButton.styleFrom(foregroundColor: color),
    );
  }
}

void _openCastSheet(BuildContext context, WidgetRef ref) {
  final vm = ref.read(castViewModelProvider);
  if (vm.phase == CastPhase.connecting) return;
  ref.read(castViewModelProvider.notifier).discover();
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => const CastSheet(),
  );
}

/// Bottom sheet: device list while idle; mini remote while active.
class CastSheet extends ConsumerWidget {
  const CastSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vm = ref.watch(castViewModelProvider);
    final isActive = vm.isActive;

    // Auto-close once the session is established: the sheet exists to pick a
    // device and show the handshake; when Rust pushes the first settled
    // status (connected/loading/playing/...), the TV has taken over and the
    // sheet is dismissed. The mini remote stays reachable by tapping the
    // cast button again. Failures keep the sheet open to show the error.
    var popped = false;
    ref.listen<CastUiState>(castViewModelProvider, (prev, next) {
      if (popped || prev?.phase != CastPhase.connecting) return;
      switch (next.phase) {
        case CastPhase.connected:
        case CastPhase.loading:
        case CastPhase.playing:
        case CastPhase.paused:
        case CastPhase.buffering:
          popped = true;
          if (context.mounted) Navigator.of(context).pop();
        case CastPhase.connecting:
        case CastPhase.error:
        case CastPhase.idle:
          break;
      }
    });

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t.cast.castToTv,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            if (isActive) _CastRemote(vm: vm) else _DeviceList(vm: vm),
            // The receiver message is only a failure when the phase is
            // error; informational messages (e.g. "media ended") are
            // surfaced through the phase label instead. Rendered as a
            // prominent banner so failures are unmissable.
            if (vm.error != null ||
                (vm.phase == CastPhase.error && vm.snapshot?.message != null))
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.error_outline,
                        size: 18,
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          [
                            vm.error,
                            if (vm.phase == CastPhase.error)
                              vm.snapshot?.message,
                          ].whereType<String>().join('\n'),
                          style: TextStyle(
                            color: Theme.of(
                              context,
                            ).colorScheme.onErrorContainer,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Discovery + device list shown when no cast session is active.
class _DeviceList extends ConsumerWidget {
  const _DeviceList({required this.vm});

  final CastUiState vm;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (vm.discovering) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Column(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 8),
              Text(context.t.cast.searchingForDevices),
            ],
          ),
        ),
      );
    }

    if (vm.devices.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(context.t.cast.noDevicesFound),
          ),
          OutlinedButton.icon(
            onPressed: ref.read(castViewModelProvider.notifier).discover,
            icon: const Icon(Icons.refresh),
            label: Text(context.t.cast.searchAgain),
          ),
          const SizedBox(height: 8),
        ],
      );
    }

    return Column(
      children: [
        for (final device in vm.devices)
          ListTile(
            leading: const Icon(Icons.tv),
            title: Text(device.friendlyName),
            subtitle: Text(
              vm.connectingDeviceId == device.uuid
                  ? context.t.cast.connecting
                  : device.model,
            ),
            trailing: vm.connectingDeviceId == device.uuid
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.chevron_right),
            // While a start is in flight, further taps are inert (the
            // session chain serializes starts anyway).
            enabled: vm.connectingDeviceId == null,
            onTap: () {
              // The sheet flips to the mini remote while connecting and
              // auto-closes once the session establishes; a failed start
              // leaves it open with the error banner at the bottom.
              ref.read(castViewModelProvider.notifier).startCast(device);
            },
          ),
        const SizedBox(height: 4),
      ],
    );
  }
}

/// Mini remote shown while a cast session is active.
class _CastRemote extends ConsumerWidget {
  const _CastRemote({required this.vm});

  final CastUiState vm;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = vm.snapshot;
    final notifier = ref.read(castViewModelProvider.notifier);
    final position = snapshot?.positionMs.toInt() ?? 0;
    final duration = snapshot?.durationMs.toInt() ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: vm.phase == CastPhase.connecting
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.cast_connected),
          title: Text(vm.deviceName ?? context.t.cast.casting),
          subtitle: Text(_phaseLabel(context, vm.phase)),
          trailing: IconButton(
            icon: const Icon(Icons.close),
            tooltip: context.t.cast.disconnect,
            onPressed: () {
              Navigator.of(context).pop();
              notifier.stop();
            },
          ),
        ),
        if (duration > 0) ...[
          LinearProgressIndicator(
            value: duration > 0 ? (position / duration).clamp(0.0, 1.0) : 0,
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  String _phaseLabel(BuildContext context, CastPhase phase) {
    switch (phase) {
      case CastPhase.connecting:
        return context.t.cast.connecting;
      case CastPhase.connected:
        return context.t.cast.connected;
      case CastPhase.loading:
        return context.t.cast.loadingMedia;
      case CastPhase.playing:
        return context.t.cast.playing;
      case CastPhase.paused:
        return context.t.cast.paused;
      case CastPhase.buffering:
        return context.t.cast.buffering;
      case CastPhase.error:
        return context.t.cast.error;
      case CastPhase.idle:
        return context.t.cast.idle;
    }
  }
}
