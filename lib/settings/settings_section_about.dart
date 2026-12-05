import 'dart:io';

import 'package:flutter/material.dart';
import '../core/snackbar_helper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../app/providers.dart';
import '../i18n/translations.g.dart';
import '../player/thumbnail_cache.dart';
import '../src/rust/api/database_api.dart' as rust_db;
import 'settings_section_card.dart';
import 'settings_view_model.dart';

class SettingsSectionAbout extends ConsumerWidget {
  const SettingsSectionAbout({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewModel = ref.watch(settingsViewModelProvider);

    return _buildAboutSection(context, ref, viewModel);
  }

  Widget _buildAboutSection(
    BuildContext context,
    WidgetRef ref,
    SettingsState viewModel,
  ) {
    return buildSectionCard(
      context: context,
      title: context.t.settings.about,
      icon: Icons.info,
      children: [
        FutureBuilder<PackageInfo>(
          future: PackageInfo.fromPlatform(),
          builder: (ctx, snapshot) {
            final version = snapshot.data?.version ?? '0.0.0';
            return ListTile(
              leading: const Icon(Icons.music_note),
              title: Text(context.t.app.name),
              subtitle: Text('${context.t.settings.version} $version'),
            );
          },
        ),
        ListTile(
          leading: const Icon(Icons.code),
          title: Text(context.t.settings.license),
          subtitle: Text(context.t.settings.licenseValue),
          trailing: const Icon(Icons.open_in_new),
          onTap: () => launchUrl(
            Uri.parse('https://github.com/MyriadOcean/beadline'),
            mode: LaunchMode.externalApplication,
          ),
        ),
        ListTile(
          leading: const Icon(Icons.policy),
          title: Text(context.t.settings.thirdPartyNotices),
          subtitle: Text(context.t.settings.thirdPartyNoticesValue),
          trailing: const Icon(Icons.open_in_new),
          onTap: () => _showThirdPartyNoticesDialog(context),
        ),
        ListTile(
          leading: Icon(
            Icons.restore,
            color: Theme.of(context).colorScheme.error,
          ),
          title: Text(
            context.t.settings.resetFactory,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          subtitle: Text(context.t.settings.resetFactoryHint),
          onTap: () => _showResetConfirmationDialog(context, ref, viewModel),
        ),
      ],
    );
  }

  void _showThirdPartyNoticesDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.policy),
        title: Text(context.t.settings.thirdPartyNoticesDialogTitle),
        content: SelectableText(context.t.settings.thirdPartyNoticesBody),
        actions: [
          TextButton(
            onPressed: () => launchUrl(
              Uri.parse('https://www.gnu.org/licenses/gpl-3.0.html'),
              mode: LaunchMode.externalApplication,
            ),
            child: Text(context.t.settings.thirdPartyNoticesLink),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(context.t.common.close),
          ),
        ],
      ),
    );
  }

  void _showResetConfirmationDialog(
    BuildContext context,
    WidgetRef ref,
    SettingsState viewModel,
  ) {
    final errorColor = Theme.of(context).colorScheme.error;

    showDialog<bool?>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(Icons.warning_amber_rounded, color: errorColor, size: 48),
        title: Text(context.t.settings.resetFactoryTitle),
        content: Text(
          '${context.t.settings.resetFactoryBody}\n\n${context.t.settings.resetFactoryItems}\n\n${context.t.settings.resetFactoryNote}\n${context.t.settings.resetFactoryRestart}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(context.t.common.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: errorColor),
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              await _performFullFactoryReset(context, ref, viewModel);
            },
            child: Text(context.t.settings.resetEverything),
          ),
        ],
      ),
    );
  }

  Future<void> _performFullFactoryReset(
    BuildContext context,
    WidgetRef ref,
    SettingsState viewModel,
  ) async {
    try {
      try {
        final playerEngine = ref.read(playerEngineProvider);
        await playerEngine.stop();
      } catch (_) {}

      try {
        final playbackStorage = ref.read(playbackStateStorageProvider);
        await playbackStorage.clearPlaybackState();
      } catch (_) {}

      try {
        final settingsStorage = ref.read(settingsStorageProvider);
        await settingsStorage.deleteSettings();
      } catch (_) {}

      try {
        await ThumbnailCache.instance.purgeOrphans({});
      } catch (_) {}

      try {
        await rust_db.closeDatabase();
      } catch (_) {}

      try {
        final settingsStorage = ref.read(settingsStorageProvider);
        final appDataDir = await settingsStorage.getSettingsDirectoryPath();
        final dbFile = File(p.join(appDataDir, 'beadline_tags.db'));
        if (dbFile.existsSync()) await dbFile.delete();
      } catch (_) {}

      exit(0);
    } catch (e) {
      if (context.mounted) {
        safeSnackBar(
          context,
          SnackBar(
            content: Text(
              context.t.dialogs.resetFailed.replaceAll('{error}', e.toString()),
            ),
          ),
        );
      }
    }
  }
}
