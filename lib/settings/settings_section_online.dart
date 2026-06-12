import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../i18n/translations.g.dart';
import 'settings_section_card.dart';

class SettingsSectionOnline extends ConsumerWidget {
  const SettingsSectionOnline({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return buildSectionCard(
      context: context,
      title: context.t.onlineProviders.title,
      icon: Icons.cloud,
      children: [
        ListTile(
          leading: const Icon(Icons.settings),
          title: Text(context.t.onlineProviders.addProvider),
          subtitle: Text(context.t.onlineProviders.noProvidersHint),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/online-providers'),
        ),
      ],
    );
  }
}
