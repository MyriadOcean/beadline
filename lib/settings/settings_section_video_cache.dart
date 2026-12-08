import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../i18n/translations.g.dart';
import '../src/rust/api/cache_api.dart';
import 'settings_section_card.dart';
import 'settings_view_model.dart';

/// Cache switches and limits. Kept next to the library section because it is a
/// storage setting, not a playback one.
class SettingsSectionVideoCache extends ConsumerWidget {
  const SettingsSectionVideoCache({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewModel = ref.watch(settingsViewModelProvider);
    final notifier = ref.read(settingsViewModelProvider.notifier);

    return buildSectionCard(
      context: context,
      title: context.t.videoCache.title,
      icon: Icons.video_library_outlined,
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.save_alt),
          title: Text(context.t.videoCache.enabled),
          subtitle: Text(context.t.videoCache.enabledHint),
          value: viewModel.videoCacheEnabled,
          onChanged: notifier.setVideoCacheEnabled,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.auto_mode),
          title: Text(context.t.videoCache.auto),
          subtitle: Text(context.t.videoCache.autoHint),
          value: viewModel.videoCacheAuto,
          onChanged: viewModel.videoCacheEnabled
              ? notifier.setVideoCacheAuto
              : null,
        ),
        _chips(
          context,
          label: context.t.videoCache.preRenderNext,
          hint: context.t.videoCache.preRenderNextHint,
          values: const [0, 1, 2, 3, 5],
          current: viewModel.videoCachePreRenderNextCount,
          labelOf: (v) => v == 0 ? context.t.common.off : '$v',
          onSelected: notifier.setVideoCachePreRenderNextCount,
          enabled: viewModel.videoCacheEnabled,
        ),
        if (viewModel.videoCachePreRenderNextCount > 0)
          _chips(
            context,
            label: context.t.videoCache.preRenderPrefix,
            values: const [10, 20, 30, 60],
            current: viewModel.videoCachePreRenderPrefixSeconds,
            labelOf: (v) => '${v}s',
            onSelected: notifier.setVideoCachePreRenderPrefixSeconds,
            enabled: viewModel.videoCacheEnabled,
          ),
        _chips(
          context,
          label: context.t.videoCache.maxSize,
          values: const [
            512 * 1024 * 1024,
            1024 * 1024 * 1024,
            2 * 1024 * 1024 * 1024,
            5 * 1024 * 1024 * 1024,
            10 * 1024 * 1024 * 1024,
            0,
          ],
          current: viewModel.videoCacheMaxBytes,
          labelOf: (v) => v == 0
              ? context.t.videoCache.unlimited
              : _bytes(v),
          onSelected: notifier.setVideoCacheMaxBytes,
          enabled: viewModel.videoCacheEnabled,
        ),
        _chips(
          context,
          label: context.t.videoCache.resolution,
          values: const [0, 1080, 2160],
          current: viewModel.videoCacheMaxHeight,
          labelOf: (v) => v == 0
              ? context.t.videoCache.sourceSize
              : '${v}p',
          onSelected: notifier.setVideoCacheMaxHeight,
          enabled: viewModel.videoCacheEnabled,
        ),
        _codecChips(context, viewModel, notifier),
        FutureBuilder<CacheStatsInfo>(
          future: cacheStats(),
          builder: (context, snapshot) {
            final stats = snapshot.data;
            final used = stats == null ? '—' : _bytes(stats.totalBytes.toInt());
            final limit = stats == null || stats.maxBytes == BigInt.zero
                ? context.t.videoCache.unlimited
                : _bytes(stats.maxBytes.toInt());
            return ListTile(
              leading: const Icon(Icons.folder_open),
              title: Text(context.t.videoCache.manage),
              subtitle: Text(
                '${context.t.videoCache.used}: $used / $limit',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/video-cache'),
            );
          },
        ),
      ],
    );
  }

  Widget _chips(
    BuildContext context, {
    required String label,
    String? hint,
    required List<int> values,
    required int current,
    required String Function(int) labelOf,
    required Future<void> Function(int) onSelected,
    required bool enabled,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.titleSmall),
          if (hint != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                hint,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final value in values)
                ChoiceChip(
                  label: Text(labelOf(value)),
                  selected: current == value,
                  onSelected: enabled ? (_) => onSelected(value) : null,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _codecChips(
    BuildContext context,
    SettingsState viewModel,
    SettingsNotifier notifier,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.t.videoCache.codec,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: Text(context.t.export.codecAvc),
                selected: viewModel.videoCacheCodec != 'av1',
                onSelected: viewModel.videoCacheEnabled
                    ? (_) => notifier.setVideoCacheCodec('avc')
                    : null,
              ),
              const ChoiceChip(
                label: Text('AV1'),
                selected: false,
                onSelected: null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _bytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit += 1;
  }
  return '${value.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
}
