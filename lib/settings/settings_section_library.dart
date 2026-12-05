import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/snackbar_helper.dart';

import '../app/providers.dart';
import '../i18n/translations.g.dart';
import '../library/library_view_model.dart';
import '../models/configuration_mode.dart';
import '../sharing/file_explorer_service.dart';
import 'settings_section_card.dart';
import 'settings_view_model.dart';

class SettingsSectionLibrary extends ConsumerWidget {
  const SettingsSectionLibrary({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewModel = ref.watch(settingsViewModelProvider);

    return Column(
      children: [
        _buildStorageSection(context, ref, viewModel),
        const SizedBox(height: 24),
        _buildDebugSection(context, ref, viewModel),
      ],
    );
  }

  Widget _buildStorageSection(
    BuildContext context,
    WidgetRef ref,
    SettingsState viewModel,
  ) {
    return buildSectionCard(
      context: context,
      title: context.t.settings.storage,
      icon: Icons.folder,
      children: [
        ListTile(
          leading: const Icon(Icons.storage),
          title: Text(context.t.settings.configMode),
          subtitle: Text(_getConfigModeLabel(context, viewModel.configMode)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _showConfigModeDialog(context, ref),
        ),
        ListTile(
          leading: const Icon(Icons.folder_open),
          title: Text(context.t.settings.libraryLocations),
          subtitle: Text(context.t.settings.libraryLocationsHint),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/library-locations'),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.sync),
          title: Text(context.t.settings.metadataWriteback),
          subtitle: Text(context.t.settings.metadataWritebackHint),
          value: viewModel.metadataWriteBack,
          onChanged: (value) => ref
              .read(settingsViewModelProvider.notifier)
              .setMetadataWriteBack(value),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.library_music),
          title: Text(context.t.settings.autoDiscoverAudio),
          subtitle: Text(context.t.settings.autoDiscoverAudioHint),
          value: viewModel.autoDiscoverAudioFiles,
          onChanged: (value) async {
            await ref
                .read(settingsViewModelProvider.notifier)
                .setAutoDiscoverAudioFiles(value);
          },
        ),
      ],
    );
  }

  Widget _buildDebugSection(BuildContext context, WidgetRef ref, SettingsState viewModel) {
    return buildSectionCard(
      context: context,
      title: context.t.settings.debug,
      icon: Icons.bug_report,
      children: [
        ListTile(
          leading: const Icon(Icons.folder_open),
          title: Text(context.t.settings.openConfigDir),
          subtitle: Text(context.t.settings.openConfigDirDesc),
          onTap: () async {
            final dir = await getConfigDirectory();
            await revealInExplorer(dir);
          },
        ),
        ListTile(
          leading: const Icon(Icons.image),
          title: Text(context.t.settings.openThumbnailCache),
          subtitle: Text(context.t.settings.openThumbnailCacheDesc),
          onTap: () async {
            final dir = await getThumbnailCacheDirectory();
            await revealInExplorer(dir);
          },
        ),
        ListTile(
          leading: const Icon(Icons.library_music),
          title: Text(context.t.settings.audioEntriesDebug),
          subtitle: Text(context.t.settings.audioEntriesDebugHint),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/audio-entries-debug'),
        ),
        ListTile(
          leading: const Icon(Icons.refresh),
          title: Text(context.t.settings.rescanAudio),
          subtitle: Text(context.t.settings.rescanAudioHint),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _rescanAudioFiles(context, ref),
        ),
      ],
    );
  }

  Future<void> _rescanAudioFiles(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.t.settings.rescanTitle),
        content: Text(
          '${ctx.t.settings.rescanBody}\n\n${ctx.t.settings.rescanNote}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(ctx.t.common.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ctx.t.settings.rescan),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    try {
      showDialog<bool?>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => _RescanProgressDialog(),
      );

      final libraryRepo = ref.read(libraryRepositoryProvider);
      await libraryRepo.deleteAllTemporarySongUnits();

      final audioDiscoveryService = ref.read(audioDiscoveryServiceProvider);
      final libraryLocationManager = ref.read(libraryLocationManagerProvider);
      final locations = await libraryLocationManager.getLocations();

      await audioDiscoveryService.discoverAudioFiles(
        locations,
        onProgress: _RescanProgressDialog.updateProgress,
      );

      debugPrint('AudioDiscovery: Discovery completed, closing dialog...');

      if (context.mounted) {
        debugPrint('AudioDiscovery: Context is mounted, popping dialog');
        Navigator.of(context, rootNavigator: true).pop();

        debugPrint(
          'AudioDiscovery: Dialog closed, starting background refresh',
        );

        final libraryViewModel = ref.read(libraryViewModelProvider.notifier);
        libraryViewModel
            .refreshAudioEntries()
            .then((_) {
              debugPrint('AudioDiscovery: Background refresh completed');
              if (context.mounted) {
                safeSnackBar(
                  context,
                  SnackBar(
                    content: Text(context.t.settings.audioRescanSuccess),
                    duration: const Duration(seconds: 2),
                  ),
                );
              }
            })
            .catchError((Object e) {
              debugPrint('AudioDiscovery: Background refresh error: $e');
            });
      } else {
        debugPrint('AudioDiscovery: Context is NOT mounted!');
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        safeSnackBar(
          context,
          SnackBar(
            content: Text(
              context.t.settings.errorRescanning.replaceAll(
                '{error}',
                e.toString(),
              ),
            ),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  void _showConfigModeDialog(BuildContext context, WidgetRef ref) {
    showDialog<bool?>(
      context: context,
      builder: (dialogContext) {
        final vm = ref.watch(settingsViewModelProvider);
        return AlertDialog(
          title: Text(context.t.settings.configMode),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.t.configModeChange.description),
              const SizedBox(height: 16),
              ...ConfigurationMode.values.map((mode) {
                final isSelected = vm.configMode == mode;
                return ListTile(
                  leading: Icon(
                    mode == ConfigurationMode.centralized
                        ? Icons.folder_special
                        : Icons.folder_open,
                  ),
                  title: Text(_getConfigModeLabel(context, mode)),
                  subtitle: Text(
                    mode == ConfigurationMode.centralized
                        ? context.t.settings.configModeCentralized
                        : context.t.settings.configModeInPlace,
                  ),
                  trailing: isSelected ? const Icon(Icons.check) : null,
                  selected: isSelected,
                  onTap: () async {
                    Navigator.of(dialogContext).pop();
                    if (!isSelected) {
                      await _confirmConfigModeChange(
                        context,
                        ref.read(settingsViewModelProvider.notifier),
                        mode,
                      );
                    }
                  },
                );
              }),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(context.t.common.cancel),
            ),
          ],
        );
      },
    );
  }

  Future<void> _confirmConfigModeChange(
    BuildContext context,
    SettingsNotifier notifier,
    ConfigurationMode newMode,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.t.dialogs.confirmModeChange),
        content: Text(
          newMode == ConfigurationMode.inPlace
              ? context.t.configModeChange.inPlaceDescription
              : context.t.configModeChange.centralizedDescription,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(context.t.common.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(context.t.dialogs.changeMode),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      final success = await notifier.changeConfigurationModeWithMigration(
        newMode,
      );

      if (context.mounted) {
        safeSnackBar(
          context,
          SnackBar(
            content: Text(
              success
                  ? 'Configuration mode changed to ${_getConfigModeLabel(context, newMode)}'
                  : 'Failed to change configuration mode: ${notifier.error ?? "Unknown error"}',
            ),
            backgroundColor: success
                ? null
                : Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  String _getConfigModeLabel(BuildContext context, ConfigurationMode mode) {
    switch (mode) {
      case ConfigurationMode.centralized:
        return context.t.settings.configModeCentralized;
      case ConfigurationMode.inPlace:
        return context.t.settings.configModeInPlace;
    }
  }
}

class _RescanProgressDialog extends StatefulWidget {
  static _RescanProgressDialogState? _currentState;

  static void updateProgress(int current, int total, String message) {
    _currentState?.updateProgress(current, total, message);
  }

  @override
  State<_RescanProgressDialog> createState() => _RescanProgressDialogState();
}

class _RescanProgressDialogState extends State<_RescanProgressDialog> {
  String _message = 'Preparing to scan...';
  int _current = 0;
  int _total = 0;

  @override
  void initState() {
    super.initState();
    _RescanProgressDialog._currentState = this;
  }

  @override
  void dispose() {
    _RescanProgressDialog._currentState = null;
    super.dispose();
  }

  void updateProgress(int current, int total, String message) {
    if (mounted) {
      setState(() {
        _current = current;
        _total = total;
        _message = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.t.dialogs.progressDialogs.rescanning),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(_message),
          if (_total > 0) ...[
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: _total > 0 ? _current / _total : null,
            ),
            const SizedBox(height: 8),
            Text(
              '$_current / $_total',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}
