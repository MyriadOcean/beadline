import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' hide UndoManager;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../app/providers.dart';
import '../i18n/translations.g.dart';
import '../library/library_view.dart';
import '../library/library_view_model.dart';
import '../models/display_mode.dart';
import '../models/lyrics_extensions.dart';
import '../models/lyrics_mode.dart';
import '../models/sharing_protocol.dart';
import '../models/song_unit.dart';
import '../models/source.dart';
import '../player/desktop_window_manager.dart' as desktop;
import '../player/display_screen.dart';
import '../room/remote_room.dart';
import '../room/room_provider.dart';
import '../player/floating_lyrics_window.dart';
import '../player/player_control_panel.dart';
import '../player/player_view_model.dart';
import '../settings/settings_view.dart';
import '../settings/settings_view_model.dart';
import '../sharing/room_view_model.dart';
import '../tags/playlists_management_page.dart';
import '../tags/tag_management_view.dart';
import '../tags/tag_view_model.dart';
import '../widgets/error_display.dart';
import '../widgets/queue_view.dart';

/// Navigation destination for the side panel
enum NavDestination { home, library, playlists, tags, settings }


/// Main home page with side navigation, main content area, and bottom control panel
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => HomePageState();
}

class HomePageState extends ConsumerState<HomePage> {
  NavDestination _currentDestination = NavDestination.home;

  // Navigation history for back button (tracks tab switches)
  final List<NavDestination> _navigationHistory = [NavDestination.home];

  // Queue view key for scroll-to-current
  final GlobalKey<QueueViewState> _queueViewKey = GlobalKey();

  // Fullscreen state
  bool _isFullscreen = false;
  bool _showFullscreenControls = false;
  Timer? _controlsHideTimer;

  // Playback position update timer
  Timer? _playbackPositionTimer;

  // Room sync timer (broadcasts queue/playback to guests)
  Timer? _roomSyncTimer;


  /// Public method to show queue (called from queue button)
  void showQueue() {
    _navigateTo(NavDestination.home);
  }

  /// Navigate to a destination, tracking history for back button
  void _navigateTo(NavDestination destination) {
    if (destination == _currentDestination) return;
    setState(() {
      _navigationHistory.add(destination);
      _currentDestination = destination;
    });
  }

  /// Go back to previous tab in history. Returns true if navigated back.
  bool _navigateBack() {
    if (_navigationHistory.length > 1) {
      setState(() {
        _navigationHistory.removeLast();
        _currentDestination = _navigationHistory.last;
      });
      return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    // Set up auto-advance callback and restore state after first frame
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _setupAutoAdvance();
      _setupPlaybackPositionUpdater();
      _restorePlaybackState();
      _setupRoomSyncTimer();
    });
  }

  void _setupRoomSyncTimer() {
    // Only active when hosting — checks periodically and broadcasts state.
    _roomSyncTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      try {
        if (!mounted) return;
        final roomVM = ref.read(roomViewModelProvider.notifier);
        if (!roomVM.isHosting) return;
        final server = ref.read(sharingServerProvider);
        if (!server.isRunning) return;
        _broadcastQueueToGuests();
        final playerVM = ref.read(playerViewModelProvider.notifier);
        if (playerVM.isPlaying) {
          _broadcastPlaybackToGuests();
        }
      } catch (_) {}
    });
  }

  /// Restore playback state when HomePage is ready
  Future<void> _restorePlaybackState() async {
    debugPrint('HomePage: Restoring playback state');
    try {
      final playerVM = ref.read(playerViewModelProvider.notifier);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      final roomVM = ref.read(roomViewModelProvider.notifier);

      // Guests receive playback state from the host — never restore local state
      if (roomVM.isGuest) {
        debugPrint('HomePage: Skipping restore for guest');
        return;
      }

      // Restore playback mode first
      await tagVM.restorePlaybackMode();
      debugPrint('HomePage: Playback mode restored: ${tagVM.playbackMode}');

      // Restore playback state (song and position)
      final restoredSongId = await playerVM.restorePlaybackState();

      if (restoredSongId != null) {
        debugPrint(
          'HomePage: Playback state restored for song: $restoredSongId',
        );
        // Force a rebuild
        if (mounted) {
          setState(() {});
        }
      } else {
        debugPrint('HomePage: No playback state to restore');
      }
    } catch (e, stackTrace) {
      debugPrint('HomePage: Failed to restore playback state: $e');
      debugPrint('Stack trace: $stackTrace');
    }
  }

  @override
  void dispose() {
    _controlsHideTimer?.cancel();
    _playbackPositionTimer?.cancel();
    _roomSyncTimer?.cancel();
    super.dispose();
  }

  void _setupAutoAdvance() {
    final playerVM = ref.read(playerViewModelProvider.notifier);
    final tagVM = ref.read(tagViewModelProvider.notifier);
    final roomVM = ref.read(roomViewModelProvider.notifier);

    playerVM.onPlaybackCompleted = () {
      // Guests never auto-advance locally — the host controls playback
      if (roomVM.isGuest) return;
      _handlePlaybackCompleted(playerVM, tagVM);
    };
  }

  void _setupPlaybackPositionUpdater() {
    // Update playback position every second (also broadcasts to guests)
    _playbackPositionTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final playerVM = ref.read(playerViewModelProvider.notifier);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      final roomVM = ref.read(roomViewModelProvider.notifier);

      if (playerVM.currentSongUnit != null) {
        tagVM.updatePlaybackPosition(playerVM.position, playerVM.isPlaying);
      }

      // Always broadcast when hosting (covers play/pause/seek changes)
      if (roomVM.isHosting) {
        _broadcastPlaybackToGuests();
      }
    });
  }

  void _handlePlaybackCompleted(
    PlayerNotifier playerVM,
    TagNotifier tagVM,
  ) async {
    // Handle remove after play
    if (tagVM.removeAfterPlay && tagVM.currentIndex >= 0) {
      unawaited(tagVM.removeFromQueue(tagVM.currentIndex));
    }

    // Advance to next song based on playback mode
    final nextSong = await tagVM.advanceToNext();
    if (nextSong != null) {
      unawaited(playerVM.play(nextSong));
    } else {
      // No more songs, stop playback
      unawaited(playerVM.stop());
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 600;

    // If fullscreen, show only display screen with overlay controls
    if (_isFullscreen) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          // Exit fullscreen instead of exiting app
          toggleFullscreen();
        },
        child: KeyboardListener(
          focusNode: FocusNode()..requestFocus(),
          autofocus: true,
          onKeyEvent: (event) {
            if (event is KeyDownEvent &&
                event.logicalKey == LogicalKeyboardKey.escape) {
              toggleFullscreen();
            }
          },
          child: Scaffold(
            body: GestureDetector(
              onTap: _toggleFullscreenControls,
              child: Stack(
                children: [
                  _buildDisplaySection(context),
                  // Top control bar (exit fullscreen)
                  if (_showFullscreenControls)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: _buildFullscreenTopBar(context),
                    ),
                  // Bottom control panel
                  if (_showFullscreenControls)
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      child: _buildBottomControlPanel(context),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    // Mobile layout with bottom navigation - handle back button properly
    if (isMobile) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) async {
          if (didPop) return;

          // Try going back in tab history first
          if (_navigateBack()) return;

          // At root tab, minimize app (keeps service alive for background playback)
          unawaited(SystemNavigator.pop());
        },
        child: Scaffold(
          body: SafeArea(
            child: Stack(
              children: [
                Column(
                  children: [
                    // Error banner if any
                    _buildErrorBanner(context),
                    // Main content
                    Expanded(child: _buildMainContent(context)),
                    // Bottom control panel
                    _buildBottomControlPanel(context),
                  ],
                ),
                // Floating lyrics overlay
                _buildFloatingLyrics(context),
              ],
            ),
          ),
          bottomNavigationBar: _buildBottomNavigation(context),
        ),
      );
    }

    // Desktop/tablet layout with side navigation
    if (Platform.isAndroid || Platform.isIOS) {
      // On mobile platforms, handle back button even in tablet layout
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) async {
          if (didPop) return;

          // Try going back in tab history first
          if (_navigateBack()) return;

          // At root tab, minimize app
          unawaited(SystemNavigator.pop());
        },
        child: Scaffold(
          body: Stack(
            children: [_buildBody(context), _buildFloatingLyrics(context)],
          ),
        ),
      );
    }

    return Scaffold(
      body: Stack(
        children: [
          _buildBody(context),
          // Floating lyrics overlay (appears over all content)
          _buildFloatingLyrics(context),
        ],
      ),
    );
  }

  void _toggleFullscreenControls() {
    setState(() {
      _showFullscreenControls = !_showFullscreenControls;
    });

    // Auto-hide controls after 3 seconds
    if (_showFullscreenControls) {
      _controlsHideTimer?.cancel();
      _controlsHideTimer = Timer(const Duration(seconds: 3), () {
        if (mounted && _isFullscreen) {
          setState(() {
            _showFullscreenControls = false;
          });
        }
      });
    }
  }

  Widget _buildFullscreenTopBar(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black.withValues(alpha: 0.7), Colors.transparent],
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.fullscreen_exit, color: Colors.white),
            onPressed: toggleFullscreen,
            tooltip: context.t.player.exitFullscreen,
            style: IconButton.styleFrom(backgroundColor: Colors.black54),
          ),
          const Spacer(),
        ],
      ),
    );
  }

  Widget _buildFloatingLyrics(BuildContext context) {
    final playerVM = ref.watch(playerViewModelProvider);
    ref.watch(roomViewModelProvider); // for room-data reactivity
    final settingsNotifier = ref.read(settingsViewModelProvider.notifier);
    final lyrics = playerVM.currentLyrics;

    // Only show floating lyrics when:
    // 1. Lyrics mode is floating
    // 2. There are valid lyrics to display (not null and not empty)
    final hasValidLyrics = lyrics != null && lyrics.isNotEmpty;
    final shouldShow =
        settingsNotifier.lyricsMode == LyricsMode.floating &&
        hasValidLyrics;

    // Use in-app overlay for all platforms (desktop_multi_window breaks playback)
    if (!shouldShow) {
      return const SizedBox.shrink();
    }

    // Apply lyrics offset for floating lyrics
    final activeHoverSource = playerVM.activeHoverSource;
    final lyricsOffset = (activeHoverSource is HoverSource)
        ? activeHoverSource.offset
        : Duration.zero;
    final lyricsPosition = playerVM.position - lyricsOffset;

    return FloatingLyricsWindow(
      lyrics: lyrics,
      position: lyricsPosition,
      onClose: () => settingsNotifier.setLyricsMode(LyricsMode.off),
    );
  }

  Widget _buildBody(BuildContext context) {
    return Column(
      children: [
        // Room indicator bar
        _buildRoomIndicator(context),
        // Error banner if any
        _buildErrorBanner(context),
        // Main content with side navigation
        Expanded(
          child: Row(
            children: [
              // Side navigation panel
              _buildSideNavigation(context),
              // Main content area
              Expanded(child: _buildMainContent(context)),
            ],
          ),
        ),
        // Bottom control panel
        _buildBottomControlPanel(context),
      ],
    );
  }

  Widget _buildBottomNavigation(BuildContext context) {
    return NavigationBar(
      selectedIndex: _currentDestination.index,
      onDestinationSelected: (index) {
        _navigateTo(NavDestination.values[index]);
      },
      destinations: [
        NavigationDestination(
          icon: const Icon(Icons.home_outlined),
          selectedIcon: const Icon(Icons.home),
          label: context.t.nav.home,
        ),
        NavigationDestination(
          icon: const Icon(Icons.library_music_outlined),
          selectedIcon: const Icon(Icons.library_music),
          label: context.t.nav.library,
        ),
        NavigationDestination(
          icon: const Icon(Icons.playlist_play_outlined),
          selectedIcon: const Icon(Icons.playlist_play),
          label: context.t.nav.playlists,
        ),
        NavigationDestination(
          icon: const Icon(Icons.label_outlined),
          selectedIcon: const Icon(Icons.label),
          label: context.t.nav.tags,
        ),
        NavigationDestination(
          icon: const Icon(Icons.settings_outlined),
          selectedIcon: const Icon(Icons.settings),
          label: context.t.nav.settings,
        ),
      ],
    );
  }

  Widget _buildSideNavigation(BuildContext context) {
    final theme = Theme.of(context);
    final isWide = MediaQuery.of(context).size.width >= 800;
    final isMobile = MediaQuery.of(context).size.width < 600;

    // On mobile, use compact navigation rail without labels
    if (isMobile) {
      return NavigationRail(
        minWidth: 56,
        selectedIndex: _currentDestination.index,
        onDestinationSelected: (index) {
          _navigateTo(NavDestination.values[index]);
        },
        leading: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Icon(
            Icons.music_note,
            size: 28,
            color: theme.colorScheme.primary,
          ),
        ),
        labelType: NavigationRailLabelType.none,
        destinations: [
          NavigationRailDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home),
            label: Text(context.t.nav.home),
          ),
          NavigationRailDestination(
            icon: const Icon(Icons.library_music_outlined),
            selectedIcon: const Icon(Icons.library_music),
            label: Text(context.t.nav.library),
          ),
          NavigationRailDestination(
            icon: const Icon(Icons.playlist_play_outlined),
            selectedIcon: const Icon(Icons.playlist_play),
            label: Text(context.t.nav.playlists),
          ),
          NavigationRailDestination(
            icon: const Icon(Icons.label_outlined),
            selectedIcon: const Icon(Icons.label),
            label: Text(context.t.nav.tags),
          ),
          NavigationRailDestination(
            icon: const Icon(Icons.settings_outlined),
            selectedIcon: const Icon(Icons.settings),
            label: Text(context.t.nav.settings),
          ),
        ],
      );
    }

    return NavigationRail(
      extended: isWide,
      minExtendedWidth: 180,
      selectedIndex: _currentDestination.index,
      onDestinationSelected: (index) {
        _navigateTo(NavDestination.values[index]);
      },
      leading: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          children: [
            Icon(Icons.music_note, size: 32, color: theme.colorScheme.primary),
            if (isWide) ...[
              const SizedBox(height: 4),
              Text(
                context.t.app.name,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ],
        ),
      ),
      destinations: [
        NavigationRailDestination(
          icon: const Icon(Icons.home_outlined),
          selectedIcon: const Icon(Icons.home),
          label: Text(context.t.nav.home),
        ),
        NavigationRailDestination(
          icon: const Icon(Icons.library_music_outlined),
          selectedIcon: const Icon(Icons.library_music),
          label: Text(context.t.nav.library),
        ),
        NavigationRailDestination(
          icon: const Icon(Icons.playlist_play_outlined),
          selectedIcon: const Icon(Icons.playlist_play),
          label: Text(context.t.nav.playlists),
        ),
        NavigationRailDestination(
          icon: const Icon(Icons.label_outlined),
          selectedIcon: const Icon(Icons.label),
          label: Text(context.t.nav.tags),
        ),
        NavigationRailDestination(
          icon: const Icon(Icons.settings_outlined),
          selectedIcon: const Icon(Icons.settings),
          label: Text(context.t.nav.settings),
        ),
      ],
    );
  }

  Widget _buildMainContent(BuildContext context) {
    // Use IndexedStack to keep all panels alive (especially home with video player)
    // This prevents video from reloading when switching between panels
    return IndexedStack(
      index: _currentDestination.index,
      children: [
        _buildHomeContent(context), // NavDestination.home
        const LibraryView(), // NavDestination.library
        const PlaylistsManagementPage(), // NavDestination.playlists
        const TagManagementView(), // NavDestination.tags
        const SettingsView(), // NavDestination.settings
      ],
    );
  }

  /// Home content: Display screen and playlist side by side
  Widget _buildHomeContent(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 600;

    final settingsNotifier = ref.read(settingsViewModelProvider.notifier);
    final hideDisplay =
        settingsNotifier.displayMode == DisplayMode.hidden;

    return LayoutBuilder(
      builder: (context, constraints) {
        // Mobile layout: Single column, no tabs
        if (isMobile) {
          if (hideDisplay) {
            return _buildPlaylistSection(context);
          }

          return Column(
            children: [
              // Display section (compact)
              SizedBox(
                height: constraints.maxHeight * 0.4,
                child: _buildDisplaySection(context),
              ),
              const Divider(height: 1),
              // Playlist section
              Expanded(child: _buildPlaylistSection(context)),
            ],
          );
        }

        // Tablet layout: Tabbed Display/Playlist
        if (constraints.maxWidth < 800) {
          if (hideDisplay) {
            return _buildPlaylistSection(context);
          }

          return DefaultTabController(
            length: 2,
            child: Column(
              children: [
                const TabBar(
                  tabs: [
                    Tab(icon: Icon(Icons.tv), text: 'Display'),
                    Tab(icon: Icon(Icons.queue_music), text: 'Playlist'),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _buildDisplaySection(context),
                      _buildPlaylistSection(context),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        // Desktop layout: Display and Playlist side by side
        if (hideDisplay) {
          return _buildPlaylistSection(context);
        }

        return Row(
          children: [
            Expanded(flex: 2, child: _buildDisplaySection(context)),
            const VerticalDivider(width: 1),
            SizedBox(width: 320, child: _buildPlaylistSection(context)),
          ],
        );
      },
    );
  }

  Widget _buildDisplaySection(BuildContext context) {
    final playerVM = ref.watch(playerViewModelProvider);
    ref.watch(roomViewModelProvider); // for room-data reactivity
    final settingsNotifier = ref.read(settingsViewModelProvider.notifier);
    final playerNotifier = ref.read(playerViewModelProvider.notifier);
    return DisplayScreen(
      viewModel: playerVM,
      notifier: playerNotifier,
      lyrics: playerVM.currentLyrics,
      lyricsMode: settingsNotifier.lyricsMode,
      displayMode: settingsNotifier.displayMode,
      enableProgress: settingsNotifier.enableLyricsProgress,
      countdownDotSize: settingsNotifier.countdownDotSize,
      countdownThreshold: settingsNotifier.countdownThreshold,
      countdownDisplaySeconds: settingsNotifier.countdownDisplaySeconds,
      nextLyricPreviewThreshold: settingsNotifier.nextLyricPreviewThreshold,
      lyricFadeDelay: settingsNotifier.lyricFadeDelay,
      isFullscreen: _isFullscreen,
      onToggleFullscreen: toggleFullscreen,
    );
  }

  void toggleFullscreen() async {
    setState(() {
      _isFullscreen = !_isFullscreen;
      _showFullscreenControls = false;
      _controlsHideTimer?.cancel();
    });

    // Toggle window fullscreen on desktop platforms
    await desktop.setDesktopFullscreen(_isFullscreen);
  }

  Widget _buildPlaylistSection(BuildContext context) {
    return QueueView(key: _queueViewKey);
  }

  void _handleGuestRemove(String songUnitId, String? groupId) {
    try {
      final client = ref.read(sharingClientProvider);
      client.send(QueueChange(
        queueId: 'shared-queue',
        action: QueueChangeAction.remove,
        entries: [{'songUnitId': songUnitId}],
        timestamp: DateTime.now().toUtc().toIso8601String(),
      ));
    } catch (_) {}
  }

  void _handleGuestReorder(int oldIndex, int newIndex) {
    try {
      final tagVM = ref.read(tagViewModelProvider.notifier);
      final sharedQM = ref.read(sharedQueueManagerProvider);
      final existingEntries = sharedQM.state.value.entries
          .map((e) => e.toJson())
          .toList();
      final queue = List<SongUnit>.from(tagVM.queue);
      if (oldIndex < 0 || newIndex < 0 || oldIndex >= queue.length || newIndex >= queue.length) return;

      final currentSongId = tagVM.currentSongUnit?.id;
      final moved = queue.removeAt(oldIndex);
      queue.insert(newIndex, moved);

      // Recompute current index based on the playing song's ID
      var currentIdx = -1;
      if (currentSongId != null) {
        currentIdx = queue.indexWhere((s) => s.id == currentSongId);
      }

      // Reorder entry metadata to match new queue order, preserving UUIDs
      final reorderedEntries = <Map<String, dynamic>>[];
      if (oldIndex < existingEntries.length && newIndex < existingEntries.length) {
        final movedEntry = existingEntries.removeAt(oldIndex);
        existingEntries.insert(newIndex, movedEntry);
        reorderedEntries.addAll(existingEntries);
      } else {
        // Fallback: rebuild with new UUIDs
        for (final s in queue) {
          reorderedEntries.add({
            'id': const Uuid().v7(),
            'songUnitId': s.id,
          });
        }
      }

      // Persist reordered entries to SharedQueueManager so
      // subsequent drags use the correct entry order.
      sharedQM.clear();
      for (final e in reorderedEntries) {
        sharedQM.addEntryFromJson(e);
      }

      final items = <QueueDisplayItem>[];
      for (var i = 0; i < queue.length; i++) {
        items.add(QueueDisplayItem.song(
          songUnit: queue[i],
          flatIndex: i,
          playlistItemId: i < reorderedEntries.length
              ? reorderedEntries[i]['id'] as String?
              : null,
        ));
      }
      tagVM.setGuestQueue(
        queueSongs: queue,
        displayItems: items,
        currentIndex: currentIdx,
      );

      // Send reorder to host with preserved entry IDs
      final client = ref.read(sharingClientProvider);
      client.send(QueueChange(
        queueId: 'shared-queue',
        action: QueueChangeAction.reorder,
        entries: reorderedEntries,
        timestamp: DateTime.now().toUtc().toIso8601String(),
      ));
    } catch (_) {}
  }

  Widget _buildBottomControlPanel(BuildContext context) {
    final isGuest = ref.watch(roomProvider) is RemoteRoom;
    final panel = Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: PlayerControlPanel(
        isHorizontal: true,
        onSongInfoTap: () {
          _navigateTo(NavDestination.home);
          Future.delayed(const Duration(milliseconds: 100), () {
            _queueViewKey.currentState?.scrollToCurrentSong();
          });
        },
      ),
    );
    if (isGuest) {
      return IgnorePointer(child: panel);
    }
    return panel;
  }

  Widget _buildRoomIndicator(BuildContext context) {
    ref.watch(roomViewModelProvider); // for reactivity on version bumps
    final roomNotifier = ref.read(roomViewModelProvider.notifier);
    final theme = Theme.of(context);
    final isGuest = roomNotifier.isGuest;
    final isHosting = roomNotifier.isHosting;
    final isLocal = roomNotifier.isLocalRoom;

    // No indicator needed for local private room (default state)
    if (isLocal) {
      return const SizedBox.shrink();
    }

    final icon = isGuest ? Icons.link : Icons.share;
    final label = isGuest
        ? roomNotifier.activeRoom.remoteHostName ?? 'Remote Room'
        : roomNotifier.myRoom.name;
    final roleLabel = isGuest ? 'Participant' : 'Host';
    final color = isGuest
        ? theme.colorScheme.tertiary
        : theme.colorScheme.primary;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      color: color.withValues(alpha: 0.1),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(color: color),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              roleLabel,
              style: theme.textTheme.labelSmall?.copyWith(
                color: color,
                fontSize: 9,
              ),
            ),
          ),
          if (isHosting) ...[
            const SizedBox(width: 8),
            Text(
              '${roomNotifier.activeRoom.participants.length} connected',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontSize: 9,
              ),
            ),
          ],
        ],
      ),
    );
  }


  Widget _buildErrorBanner(BuildContext context) {
    final playerVM = ref.watch(playerViewModelProvider);
    final libraryVM = ref.watch(libraryViewModelProvider);
    final tagVM = ref.watch(tagViewModelProvider);
    final errors = <String>[];
    if (playerVM.error != null) errors.add(playerVM.error!);
    if (libraryVM.error != null) errors.add(libraryVM.error!);
    if (tagVM.error != null) errors.add(tagVM.error!);

    if (errors.isEmpty) return const SizedBox.shrink();

    return ErrorBanner(
      message: errors.first,
      onDismiss: () {
        ref.read(playerViewModelProvider.notifier).clearError();
        ref.read(libraryViewModelProvider.notifier).clearError();
        ref.read(tagViewModelProvider.notifier).clearError();
      },
    );
  }

  // ---- Broadcast helpers (host -> guests) ----

  void _broadcastQueueToGuests() {
    try {
      final server = ref.read(sharingServerProvider);
      if (!server.isRunning) return;
      final tagVM = ref.read(tagViewModelProvider.notifier);
      final queue = tagVM.queue;
      final entries = <Map<String, dynamic>>[];
      final now = DateTime.now().toUtc().toIso8601String();
      for (var i = 0; i < queue.length; i++) {
        final song = queue[i];
        entries.add({
          'id': const Uuid().v7(),
          'songUnitId': song.id,
          'order': i,
          'addedByUserId': 'host',
          'addedByDeviceName': 'Host',
          'addedAt': now,
        });
      }
      server.broadcast(QueueSync(
        queueId: 'shared-queue',
        entries: entries,
      ));
    } catch (_) {}
  }

  void _broadcastPlaybackToGuests() {
    try {
      final server = ref.read(sharingServerProvider);
      if (!server.isRunning) return;
      final playerVM = ref.read(playerViewModelProvider.notifier);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      final currentSong = tagVM.currentSongUnit;
      final songId = currentSong?.id ?? '';
      server.broadcast(PlaybackSync(
        songUnitId: songId,
        positionMs: playerVM.position.inMilliseconds,
        durationMs: playerVM.duration.inMilliseconds,
        isPlaying: playerVM.isPlaying,
        queueIndex: tagVM.currentIndex,
        timestamp: DateTime.now().toUtc().toIso8601String(),
      ));
    } catch (_) {}
  }
}
