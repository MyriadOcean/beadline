import 'package:flutter/material.dart';
import '../core/snackbar_helper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import '../i18n/translations.g.dart';
import '../library/library_view_model.dart';
import 'settings_section_about.dart';
import 'settings_section_appearance.dart';
import 'settings_section_library.dart';
import 'settings_section_online.dart';
import 'settings_section_room.dart';
import 'settings_view_model.dart';

class SettingsView extends ConsumerStatefulWidget {
  const SettingsView({super.key});

  @override
  ConsumerState<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends ConsumerState<SettingsView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final notifier = ref.read(settingsViewModelProvider.notifier);
      notifier
        ..loadSettings()
        ..setAutoDiscoverCallback(() async {
          if (!mounted) return;
          await _triggerAutoDiscoveryScan();
        })
        ..setAutoDiscoverDisabledCallback(() async {
          if (!mounted) return;
          await _clearAudioEntries();
        });
    });
  }

  Future<void> _triggerAutoDiscoveryScan() async {
    try {
      final permissionService = ref.read(permissionServiceProvider);
      final hasPermissions = await permissionService.hasStoragePermissions();

      if (!hasPermissions) {
        final granted = await permissionService.requestStoragePermissions();

        if (!granted) {
          if (!mounted) return;

          final shouldOpenSettings = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(context.t.settings.storagePermissionTitle),
              content: Text(context.t.settings.storagePermissionBody),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(context.t.common.cancel),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(context.t.settings.openSettings),
                ),
              ],
            ),
          );

          if (shouldOpenSettings == true) {
            await permissionService.openSettings();
          }
          return;
        }
      }

      if (!mounted) return;
      showDialog<bool?>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => _AutoDiscoveryProgressDialog(),
      );

      final audioDiscoveryService = ref.read(audioDiscoveryServiceProvider);
      final libraryLocationManager = ref.read(libraryLocationManagerProvider);
      final locations = await libraryLocationManager.getLocations();

      if (locations.isEmpty) {
        if (mounted) {
          Navigator.of(context, rootNavigator: true).pop();
          safeSnackBar(
            context,
            SnackBar(
              content: Text(context.t.dialogs.noLibraryLocationsConfigured),
              duration: const Duration(seconds: 2),
            ),
          );
        }
        return;
      }

      final result = await audioDiscoveryService.discoverAudioFiles(
        locations,
        onProgress: _AutoDiscoveryProgressDialog.updateProgress,
      );

      if (!mounted) return;

      Navigator.of(context, rootNavigator: true).pop();

      final libraryViewModel = ref.read(libraryViewModelProvider.notifier);
      await libraryViewModel.refreshAudioEntries();

      if (mounted) {
        safeSnackBar(
          context,
          SnackBar(
            content: Text(
              context.t.settings.foundAudioFiles.replaceAll(
                '{count}',
                result.discovered.toString(),
              ),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      safeSnackBar(
        context,
        SnackBar(
          content: Text(
            context.t.settings.errorScanning.replaceAll(
              '{error}',
              e.toString(),
            ),
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  Future<void> _clearAudioEntries() async {
    try {
      final libraryRepo = ref.read(libraryRepositoryProvider);
      await libraryRepo.deleteAllTemporarySongUnits();

      final libraryViewModel = ref.read(libraryViewModelProvider.notifier);
      await libraryViewModel.refreshAudioEntries();

      if (mounted) {
        safeSnackBar(
          context,
          SnackBar(
            content: Text(context.t.settings.audioEntriesCleared),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      safeSnackBar(
        context,
        SnackBar(
          content: Text(
            context.t.settings.errorClearingAudio.replaceAll(
              '{error}',
              e.toString(),
            ),
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = ref.watch(settingsViewModelProvider);

    if (viewModel.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (viewModel.error != null) {
      return _buildErrorState(context, viewModel);
    }

    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.all(16),
          children: const [
            SettingsSectionRoom(),
            SizedBox(height: 24),
            SettingsSectionAppearance(),
            SizedBox(height: 24),
            SettingsSectionLibrary(),
            SizedBox(height: 24),
            SettingsSectionOnline(),
            SizedBox(height: 24),
            SettingsSectionAbout(),
          ],
        ),
        if (viewModel.isMigrating) _buildMigrationOverlay(context, viewModel),
      ],
    );
  }

  Widget _buildMigrationOverlay(BuildContext context, SettingsState viewModel) {
    final theme = Theme.of(context);
    final progress = viewModel.migrationTotal > 0
        ? viewModel.migrationCurrent / viewModel.migrationTotal
        : null;

    return Container(
      color: Colors.black54,
      child: Center(
        child: Card(
          margin: const EdgeInsets.all(32),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                Text(
                  context.t.settings.migratingConfig,
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  viewModel.migrationProgress,
                  style: theme.textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                if (progress != null) ...[
                  const SizedBox(height: 16),
                  LinearProgressIndicator(value: progress),
                  const SizedBox(height: 8),
                  Text(
                    '${viewModel.migrationCurrent} / ${viewModel.migrationTotal}',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildErrorState(BuildContext context, SettingsState viewModel) {
    final theme = Theme.of(context);

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.error_outline, size: 64, color: theme.colorScheme.error),
          const SizedBox(height: 16),
          Text(context.t.common.error, style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            viewModel.error ?? 'Unknown error',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: () {
              ref.read(settingsViewModelProvider.notifier)
                ..clearError()
                ..loadSettings();
            },
            icon: const Icon(Icons.refresh),
            label: Text(context.t.common.retry),
          ),
        ],
      ),
    );
  }
}

class _AutoDiscoveryProgressDialog extends StatefulWidget {
  static _AutoDiscoveryProgressDialogState? _currentState;

  static void updateProgress(int current, int total, String message) {
    _currentState?.updateProgress(current, total, message);
  }

  @override
  State<_AutoDiscoveryProgressDialog> createState() =>
      _AutoDiscoveryProgressDialogState();
}

class _AutoDiscoveryProgressDialogState
    extends State<_AutoDiscoveryProgressDialog> {
  String _message = 'Scanning for audio files...';
  int _current = 0;
  int _total = 0;

  @override
  void initState() {
    super.initState();
    _AutoDiscoveryProgressDialog._currentState = this;
  }

  @override
  void dispose() {
    _AutoDiscoveryProgressDialog._currentState = null;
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
      title: Text(context.t.dialogs.progressDialogs.discovering),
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
