import 'package:flutter/material.dart';
import '../core/snackbar_helper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import '../i18n/translations.g.dart';
import '../library/library_view_model.dart';
import 'settings_section_about.dart';
import 'settings_section_appearance.dart';
import 'settings_section_library.dart';
import 'settings_section_video_cache.dart';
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

  /// Below this width the page uses the original stacked-group layout; at or
  /// above it a left tab rail and a single settings pane are used.
  static const double _wideBreakpoint = 900;

  int _selectedTab = 0;

  @override
  Widget build(BuildContext context) {
    final viewModel = ref.watch(settingsViewModelProvider);

    if (viewModel.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (viewModel.error != null) {
      return _buildErrorState(context, viewModel);
    }

    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= _wideBreakpoint;
          return Stack(
            fit: StackFit.expand,
            children: [
              wide ? _buildWide(context) : _buildNarrow(context),
              if (viewModel.isMigrating)
                _buildMigrationOverlay(context, viewModel),
            ],
          );
        },
      ),
    );
  }

  /// Narrow layout: a drill-down list of the top-level categories. Selecting
  /// one opens its options on a nested page, instead of expanding every group
  /// on the settings root.
  Widget _buildNarrow(BuildContext context) {
    final categories = _categories(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final category in categories)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: Icon(category.icon),
                title: Text(category.label),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _openCategory(context, category),
              ),
            ),
          ),
      ],
    );
  }

  void _openCategory(BuildContext context, _SettingsCategory category) {
    if (!context.mounted) return;
    Navigator.of(context).push(_SettingsPageRoute(category));
  }

  /// Wide layout: a category rail on the left, the selected options on the
  /// right.
  Widget _buildWide(BuildContext context) {
    final categories = _categories(context);
    final selected = _selectedTab.clamp(0, categories.length - 1);
    final theme = Theme.of(context);

    return Row(
      children: [
        Container(
          width: 240,
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            border: Border(
              right: BorderSide(color: theme.dividerColor),
            ),
          ),
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
            children: [
              for (var i = 0; i < categories.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: ListTile(
                    selected: i == selected,
                    selectedTileColor: theme.colorScheme.secondaryContainer,
                    selectedColor: theme.colorScheme.onSecondaryContainer,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    leading: Icon(categories[i].icon),
                    title: Text(
                      categories[i].label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => setState(() => _selectedTab = i),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: categories[selected].builder(context),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// The top-level settings categories, shared by the mobile drill-down list
  /// and the wide tab rail. Playback and casting live inside Room, matching
  /// the previous grouped settings page.
  List<_SettingsCategory> _categories(BuildContext context) {
    return [
      _SettingsCategory(
        icon: Icons.meeting_room_outlined,
        label: context.t.room.title,
        builder: (_) => const SettingsSectionRoom(),
      ),
      _SettingsCategory(
        icon: Icons.palette_outlined,
        label: context.t.settings.appearance,
        builder: (_) => const SettingsSectionAppearance(),
      ),
      _SettingsCategory(
        icon: Icons.folder_outlined,
        label: context.t.nav.library,
        builder: (_) => const SettingsSectionLibrary(),
      ),
      _SettingsCategory(
        icon: Icons.video_library_outlined,
        label: context.t.videoCache.title,
        builder: (_) => const SettingsSectionVideoCache(),
      ),
      _SettingsCategory(
        icon: Icons.cloud_outlined,
        label: context.t.onlineProviders.title,
        builder: (_) => const SettingsSectionOnline(),
      ),
      _SettingsCategory(
        icon: Icons.info_outline,
        label: context.t.settings.about,
        builder: (_) => const SettingsSectionAbout(),
      ),
    ];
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

/// One top-level settings category. The mobile root lists these and pushes a
/// detail page; the wide layout shows them in the left rail.
class _SettingsCategory {
  const _SettingsCategory({
    required this.icon,
    required this.label,
    required this.builder,
  });

  final IconData icon;
  final String label;
  final WidgetBuilder builder;
}

/// Slide-only route: no fade, no scale. The cross-fade of the default Material
/// route is uncomfortable for users sensitive to motion, so the drill-down
/// opens with a plain horizontal slide instead.
class _SettingsPageRoute extends PageRouteBuilder<void> {
  _SettingsPageRoute(this.category)
      : super(
          transitionDuration: const Duration(milliseconds: 220),
          reverseTransitionDuration: const Duration(milliseconds: 180),
          pageBuilder: (context, animation, secondaryAnimation) =>
              _SettingsDetailPage(category: category),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            return SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.06, 0),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            );
          },
        );

  final _SettingsCategory category;
}

/// A nested settings page (mobile drill-down).
class _SettingsDetailPage extends StatelessWidget {
  const _SettingsDetailPage({required this.category});

  final _SettingsCategory category;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(category.label)),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [category.builder(context)],
        ),
      ),
    );
  }
}
