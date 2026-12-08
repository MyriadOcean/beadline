import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import 'settings_section_card.dart';
import 'settings_view_model.dart';

class SettingsSectionAppearance extends ConsumerWidget {
  const SettingsSectionAppearance({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewModel = ref.watch(settingsViewModelProvider);

    return Column(
      children: [
        _buildUserSection(context, ref, viewModel),
        const SizedBox(height: 24),
        _buildAppearanceSection(context, ref, viewModel),
      ],
    );
  }

  Widget _buildUserSection(
    BuildContext context,
    WidgetRef ref,
    SettingsState viewModel,
  ) {
    return buildSectionCard(
      context: context,
      title: context.t.settings.user,
      icon: Icons.person,
      children: [
        ListTile(
          leading: CircleAvatar(
            backgroundColor: Theme.of(context).colorScheme.primaryContainer,
            child: Text(
              viewModel.username.isNotEmpty
                  ? viewModel.username[0].toUpperCase()
                  : '?',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onPrimaryContainer,
              ),
            ),
          ),
          title: Text(context.t.settings.username),
          subtitle: Text(viewModel.username),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _showUsernameDialog(context, ref),
        ),
      ],
    );
  }

  Widget _buildAppearanceSection(
    BuildContext context,
    WidgetRef ref,
    SettingsState viewModel,
  ) {
    return buildSectionCard(
      context: context,
      title: context.t.settings.appearance,
      icon: Icons.palette,
      children: [
        ListTile(
          leading: const Icon(Icons.brightness_6),
          title: Text(context.t.settings.theme),
          subtitle: Text(_getThemeModeLabel(context, viewModel.themeMode)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _showThemeModeDialog(context, ref),
        ),
        ListTile(
          leading: const Icon(Icons.color_lens),
          title: Text(context.t.settings.accentColor),
          subtitle: Text(context.t.settings.accentColorHint),
          trailing: Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: viewModel.primaryColorSeed != null
                  ? Color(viewModel.primaryColorSeed!)
                  : Theme.of(context).colorScheme.primary,
              shape: BoxShape.circle,
            ),
          ),
          onTap: () => _showColorPickerDialog(context, ref),
        ),
        ListTile(
          leading: const Icon(Icons.language),
          title: Text(context.t.settings.language),
          subtitle: Text(_getLanguageLabel(context, viewModel.languageCode)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _showLanguageDialog(context, ref),
        ),
      ],
    );
  }

  void _showUsernameDialog(BuildContext context, WidgetRef ref) {
    final state = ref.watch(settingsViewModelProvider);
    final notifier = ref.read(settingsViewModelProvider.notifier);
    final controller = TextEditingController(text: state.username);

    showDialog<bool?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.t.settings.username),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(labelText: context.t.settings.username),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(ctx.t.common.cancel),
          ),
          FilledButton(
            onPressed: () {
              if (controller.text.isNotEmpty) {
                notifier.setUsername(controller.text);
              }
              Navigator.of(ctx).pop();
            },
            child: Text(ctx.t.common.save),
          ),
        ],
      ),
    );
  }

  void _showThemeModeDialog(BuildContext context, WidgetRef ref) {
    final state = ref.watch(settingsViewModelProvider);
    final notifier = ref.read(settingsViewModelProvider.notifier);
    showDialog<bool?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.t.settings.theme),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildThemeOption(
              ctx,
              state.themeMode == 'system',
              'system',
              ctx.t.settings.themeSystem,
              Icons.brightness_auto,
              notifier,
            ),
            _buildThemeOption(
              ctx,
              state.themeMode == 'light',
              'light',
              ctx.t.settings.themeLight,
              Icons.light_mode,
              notifier,
            ),
            _buildThemeOption(
              ctx,
              state.themeMode == 'dark',
              'dark',
              ctx.t.settings.themeDark,
              Icons.dark_mode,
              notifier,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildThemeOption(
    BuildContext context,
    bool isSelected,
    String value,
    String label,
    IconData icon,
    SettingsNotifier notifier,
  ) {
    return ListTile(
      leading: Icon(icon),
      title: Text(label),
      trailing: isSelected ? const Icon(Icons.check) : null,
      selected: isSelected,
      onTap: () {
        notifier.setThemeMode(value);
        Navigator.of(context).pop();
      },
    );
  }

  void _showColorPickerDialog(BuildContext context, WidgetRef ref) {
    final state = ref.watch(settingsViewModelProvider);
    final notifier = ref.read(settingsViewModelProvider.notifier);
    final colors = [
      Colors.blue,
      Colors.indigo,
      Colors.purple,
      Colors.pink,
      Colors.red,
      Colors.orange,
      Colors.amber,
      Colors.green,
      Colors.teal,
      Colors.cyan,
    ];

    showDialog<bool?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.t.settings.accentColor),
        content: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            InkWell(
              onTap: () {
                notifier.setPrimaryColorSeed(null);
                Navigator.of(ctx).pop();
              },
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Colors.blue, Colors.purple],
                  ),
                  shape: BoxShape.circle,
                  border: state.primaryColorSeed == null
                      ? Border.all(color: Colors.white, width: 3)
                      : null,
                ),
                child: state.primaryColorSeed == null
                    ? const Icon(Icons.check, color: Colors.white)
                    : null,
              ),
            ),
            ...colors.map((color) {
              final colorValue = color.value;
              final isSelected = state.primaryColorSeed == colorValue;
              return InkWell(
                onTap: () {
                  notifier.setPrimaryColorSeed(colorValue);
                  Navigator.of(ctx).pop();
                },
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: isSelected
                        ? Border.all(color: Colors.white, width: 3)
                        : null,
                  ),
                  child: isSelected
                      ? const Icon(Icons.check, color: Colors.white)
                      : null,
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  void _showLanguageDialog(BuildContext context, WidgetRef ref) {
    final state = ref.watch(settingsViewModelProvider);
    final notifier = ref.read(settingsViewModelProvider.notifier);
    showDialog<bool?>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final current = state.languageCode;
          final languages = [
            (null, ctx.t.settings.languageSystemDefault, ''),
            ('en', 'English', ''),
            ('zh-Hans', '简体中文', ''),
            ('zh-Hant', '繁體中文', ''),
          ];
          return AlertDialog(
            title: Text(ctx.t.settings.language),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: languages.map((lang) {
                final isSelected = current == lang.$1;
                return ListTile(
                  title: Text(lang.$2),
                  trailing: isSelected ? const Icon(Icons.check) : null,
                  selected: isSelected,
                  onTap: () async {
                    await notifier.setLanguageCode(lang.$1);
                    if (lang.$1 != null) {
                      await LocaleSettings.setLocaleRaw(lang.$1!);
                    } else {
                      await LocaleSettings.useDeviceLocale();
                    }
                    setDialogState(() {});
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                );
              }).toList(),
            ),
          );
        },
      ),
    );
  }

  String _getThemeModeLabel(BuildContext context, String mode) {
    switch (mode) {
      case 'light':
        return context.t.settings.themeLight;
      case 'dark':
        return context.t.settings.themeDark;
      default:
        return context.t.settings.themeSystem;
    }
  }

  String _getLanguageLabel(BuildContext context, String? code) {
    switch (code) {
      case 'en':
        return 'English';
      case 'zh-Hans':
        return '简体中文';
      case 'zh-Hant':
        return '繁體中文';
      default:
        return context.t.settings.languageSystemDefault;
    }
  }
}
