import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import '../i18n/translations.g.dart';
import '../sharing/room_view_model.dart';
import 'settings_section_card.dart';
import 'settings_view_model.dart';

/// Device-local opt-in for contributing this guest's library to the room.
///
/// The host grant is enforced separately (roster `canProvideLibrary`); this
/// card is only shown when the host allows it.
class GuestLibraryConsentCard extends ConsumerWidget {
  const GuestLibraryConsentCard({
    super.key,
    required this.songCount,
    required this.playlistCount,
  });

  final int songCount;
  final int playlistCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsViewModelProvider).settings;
    final repository = ref.read(settingsRepositoryProvider);
    final roomVM = ref.read(roomViewModelProvider.notifier);
    final shareSongs = settings?.providerShareSongs ?? false;
    final sharePlaylists = settings?.providerSharePlaylists ?? false;
    final sharing = shareSongs || sharePlaylists;

    return buildSectionCard(
      context: context,
      title: context.t.room.shareMyLibrary,
      icon: Icons.library_add,
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.music_note),
          title: Text(context.t.room.shareSongs),
          value: shareSongs,
          onChanged: (value) async {
            await repository.setProviderShareSongs(value);
            await roomVM.syncProviderConsent();
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.playlist_play),
          title: Text(context.t.room.sharePlaylists),
          value: sharePlaylists,
          onChanged: (value) async {
            await repository.setProviderSharePlaylists(value);
            await roomVM.syncProviderConsent();
          },
        ),
        ListTile(
          leading: Icon(sharing ? Icons.cloud_upload : Icons.cloud_off),
          title: Text(
            sharing
                ? context.t.room.sharingLibraryStatus
                      .replaceAll('{songs}', '$songCount')
                      .replaceAll('{playlists}', '$playlistCount')
                : context.t.room.notSharingLibrary,
          ),
        ),
      ],
    );
  }
}
