import 'package:beadline/models/lyric_font.dart';
import 'package:beadline/room/room_state.dart';
import 'package:beadline/sharing/room_view_model.dart';
import 'package:beadline/src/rust/api/sharing_api.dart';

/// A [RoomNotifier] with in-memory settings and configurable role/capability,
/// for widget and settings tests that should not boot the sharing/Rust graph.
class FakeRoomNotifier extends RoomNotifier {
  FakeRoomNotifier({
    this.hosting = true,
    this.roleValue = RoomRole.host,
    this.guest = false,
    this.canAdd = true,
    this.canProvide = false,
    this.activeRoomValue,
    RoomSettings? settings,
  }) : _settings = settings ?? defaultRoomSettings();

  final bool hosting;
  final RoomRole roleValue;
  final bool guest;
  final bool canAdd;
  final bool canProvide;
  final ActiveRoomState? activeRoomValue;
  RoomSettings _settings;

  @override
  ActiveRoomState get activeRoom => activeRoomValue ?? super.activeRoom;

  @override
  RoomState build() => const RoomState();

  @override
  RoomSettings get effectiveSettings => _settings;

  @override
  bool get isHosting => hosting;

  @override
  RoomRole get role => roleValue;

  @override
  bool get isGuest => guest;

  @override
  bool get isViewingRemoteCatalog => guest;

  @override
  bool get canPlayLocally => !guest;

  @override
  bool get canAddToQueue => canAdd;

  @override
  bool get canProvideLibrary => canProvide;

  @override
  Future<void> updateRoomSettings(RoomSettings settings) async {
    _settings = settings;
  }

  int syncProviderConsentCalls = 0;

  @override
  Future<void> syncProviderConsent() async {
    syncProviderConsentCalls++;
  }
}

/// The same defaults `room_state.dart` seeds the cached room with.
RoomSettings defaultRoomSettings() => const RoomSettings(
  lyricsMode: LyricsMode.off,
  displayMode: DisplayMode.enabled,
  enableLyricsProgress: false,
  countdownDotSize: 20,
  countdownThreshold: 5,
  countdownDisplaySeconds: 3,
  nextLyricPreviewThreshold: 10,
  lyricFadeDelay: 3,
  lyricFontFamily: kBundledLyricFontFamily,
  skipIntro: false,
  skipBridge: false,
  skipOutro: false,
  breakKeepBeginning: 1,
  breakKeepEnd: 5,
  audioMode: 'original',
  playbackMode: 'sequential',
  sourceSelection: {},
  volume: 1,
  muted: false,
  guestContentPolicy: GuestContentPolicy.disabled,
  playbackDeviceRouting: PlaybackDeviceRouting(
    mode: PlaybackRoutingMode.hostOnly,
    customDeviceIds: [],
  ),
  defaultParticipantPermissions: ParticipantPermissions(
    canAddToQueue: true,
    canViewLibrary: true,
    canViewPlaylists: true,
    canControlPlayback: true,
    canSkip: true,
    canSeek: true,
    canRemoveFromQueue: true,
    canRearrangeQueue: true,
    canShuffleQueue: true,
    canUseRemoveAfterPlay: true,
    canProvideLibrary: false,
  ),
);
