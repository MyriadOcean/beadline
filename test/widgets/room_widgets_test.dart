import 'package:beadline/app/providers.dart';
import 'package:beadline/data/file_system_service.dart';
import 'package:beadline/data/settings_storage.dart';
import 'package:beadline/i18n/translations.g.dart';
import 'package:beadline/models/app_settings.dart';
import 'package:beadline/room/room_content.dart';
import 'package:beadline/room/room_content_cache.dart';
import 'package:beadline/room/room_playlists_view.dart';
import 'package:beadline/sharing/participant_list_view.dart';
import 'package:beadline/settings/guest_library_consent_card.dart';
import 'package:beadline/settings/settings_repository.dart';
import 'package:beadline/settings/settings_view_model.dart';
import 'package:beadline/sharing/room_settings_view.dart';
import 'package:beadline/sharing/room_view_model.dart';
import 'package:beadline/src/rust/api/sharing_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test_helpers/fake_room_notifier.dart';

class _FakeContentNotifier extends RoomContentNotifier {
  _FakeContentNotifier(this.content);

  final RoomContent content;

  @override
  RoomContent build() => content;
}

class _MemorySettingsStorage extends SettingsStorage {
  AppSettings _settings = AppSettings.defaults();

  @override
  Future<AppSettings> loadSettings() async => _settings;

  @override
  Future<void> saveSettings(AppSettings settings) async {
    _settings = settings;
  }
}

class _FakeSettingsNotifier extends SettingsNotifier {
  _FakeSettingsNotifier(this.settings);

  final AppSettings settings;

  @override
  SettingsState build() => SettingsState(settings: settings);
}

RoomContent _content() => RoomContent.fromJson({
  'revision': 1,
  'songs': [
    {
      'id': 'host-1',
      'metadata': {'title': 'Host Song', 'artists': ['A'], 'album': 'X'},
      'sources': <String, dynamic>{},
      'preferences': <String, dynamic>{},
    },
    {
      'id': 'provider-1',
      'metadata': {'title': 'Guest Song', 'artists': ['B'], 'album': 'Y'},
      'sources': <String, dynamic>{},
      'preferences': <String, dynamic>{},
      'libraryLocationId': 'provider:dev-1',
    },
  ],
  'playlists': [
    {
      'id': 'host-list',
      'name': 'Host List',
      'items': [
        {'songUnitId': 'host-1', 'order': 0},
      ],
    },
    {
      'id': 'guest-list',
      'name': 'Guest List',
      'providerId': 'dev-1',
      'providerName': 'Phone',
      'items': [
        {'songUnitId': 'provider-1', 'order': 0},
      ],
    },
  ],
  'providers': [
    {
      'deviceId': 'dev-1',
      'deviceName': 'Phone',
      'serverUrl': 'http://10.0.0.2:19000',
      'shareSongs': true,
      'sharePlaylists': true,
    },
  ],
});

Widget _app(Widget child) {
  return TranslationProvider(
    child: MaterialApp(home: Scaffold(body: child)),
  );
}

void main() {
  testWidgets('room playlists view renders host and provider playlists',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          roomContentProvider.overrideWith(
            () => _FakeContentNotifier(_content()),
          ),
          roomViewModelProvider.overrideWith(
            () => FakeRoomNotifier(
              hosting: false,
              guest: true,
              roleValue: RoomRole.participant,
              canAdd: true,
            ),
          ),
        ],
        child: _app(const RoomPlaylistsView()),
      ),
    );

    expect(find.text('Host List'), findsOneWidget);
    expect(find.text('Guest List'), findsOneWidget);
    expect(find.textContaining('Provided by Phone'), findsOneWidget);

    await tester.tap(find.text('Host List'));
    await tester.pumpAndSettle();
    expect(find.text('Host Song'), findsOneWidget);
  });

  testWidgets('host policy card changes the guest content policy',
      (tester) async {
    final room = FakeRoomNotifier();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          roomViewModelProvider.overrideWith(() => room),
        ],
        child: _app(const RoomSettingsView()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Guest Libraries'), 300);
    await tester.pumpAndSettle();

    expect(find.text('Guest Libraries'), findsOneWidget);
    await tester.tap(find.text('Enabled for all guests'));
    await tester.pumpAndSettle();

    expect(
      room.effectiveSettings.guestContentPolicy,
      GuestContentPolicy.enabled,
    );
  });

  testWidgets('participant tile marks a connected provider', (tester) async {
    final settings = defaultRoomSettings();
    final room = FakeRoomNotifier(
      activeRoomValue: ActiveRoomState(
        room: Room(
          id: 'room-1',
          name: 'Room',
          isShared: true,
          settings: settings,
        ),
        role: RoomRole.host,
        participants: [
          RoomParticipant(
            deviceId: 'dev-1',
            deviceName: 'Phone',
            role: RoomRole.participant,
            permissions: settings.defaultParticipantPermissions,
          ),
        ],
        connectionState: 'connected',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          roomViewModelProvider.overrideWith(() => room),
          roomContentProvider.overrideWith(
            () => _FakeContentNotifier(_content()),
          ),
        ],
        child: _app(const ParticipantListView()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Phone'), findsOneWidget);
    expect(find.text('Share Their Library'), findsOneWidget);
  });

  testWidgets('guest consent card persists the share song toggle',
      (tester) async {
    final room = FakeRoomNotifier(
      hosting: false,
      guest: true,
      roleValue: RoomRole.participant,
      canProvide: true,
    );
    final storage = _MemorySettingsStorage();
    final repository = SettingsRepository(storage, FileSystemService());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          roomViewModelProvider.overrideWith(() => room),
          settingsRepositoryProvider.overrideWithValue(repository),
          settingsViewModelProvider.overrideWith(
            () => _FakeSettingsNotifier(AppSettings.defaults()),
          ),
        ],
        child: _app(
          const GuestLibraryConsentCard(songCount: 3, playlistCount: 2),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Share my library with this room'), findsOneWidget);
    expect(find.text('Not sharing your library'), findsOneWidget);

    await tester.tap(find.text('Share songs'));
    await tester.pumpAndSettle();

    final saved = await repository.loadSettings();
    expect(saved.providerShareSongs, isTrue);
    expect(room.syncProviderConsentCalls, 1);
  });
}
