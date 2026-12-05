import '../models/lyric_font.dart';
import '../src/rust/api/sharing_api.dart';
import 'room_extensions.dart';

/// Read room state directly from Rust.
/// No Flutter wrappers — Rust is the single source of truth.

/// Synchronous cache of the active room state.
/// Updated by RoomService after async FRB calls.
ActiveRoomState _cachedActiveRoomState = ActiveRoomState(
  room: Room(
    id: '',
    name: '',
    isShared: false,
    settings: RoomSettings(
      lyricsMode: LyricsMode.off,
      displayMode: DisplayMode.enabled,
      enableLyricsProgress: false,
      countdownDotSize: 20.0,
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
      volume: 1.0,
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
    ),
  ),
  role: RoomRole.host,
  participants: [],
  connectionState: 'disconnected',
);

/// Update the cached active room state.
void updateCachedActiveRoomState(ActiveRoomState state) {
  _cachedActiveRoomState = state;
}

/// Synchronous access to cached active room state.
ActiveRoomState get activeRoomState => _cachedActiveRoomState;

/// Synchronous access to cached room.
Room getRoomSync() => _cachedActiveRoomState.room;

/// Permission checks.
bool get canControlPlayback => activeRoomState.myPermissions.canControlPlayback;
bool get canSkip => activeRoomState.myPermissions.canSkip;
bool get canSeek => activeRoomState.myPermissions.canSeek;
bool get canRemoveFromQueue => activeRoomState.myPermissions.canRemoveFromQueue;
bool get canRearrangeQueue => activeRoomState.myPermissions.canRearrangeQueue;

/// Role checks.
bool get isGuest => activeRoomState.isGuest;
bool get isHosting => activeRoomState.isHosting;
bool get isLocalRoom => activeRoomState.isLocalRoom;
