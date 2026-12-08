import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated_io.dart';
import 'package:go_router/go_router.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;

import 'app/providers.dart';
import 'app/router.dart';
import 'app/theme.dart';
import 'core/keyboard_shortcuts.dart';
import 'data/settings_storage.dart';
import 'i18n/translations.g.dart';
import 'library/file_system_watcher.dart';
import 'library/library_location_setup_dialog.dart';
import 'library/library_view_model.dart';
import 'models/app_settings.dart';
import 'models/display_mode.dart' as app_display;
import 'models/sharing_protocol.dart';
import 'player/cast_view_model.dart';
import 'player/desktop_window_manager.dart' as desktop;
import 'player/player_engine.dart' show AudioMode;
import 'player/player_view_model.dart';
import 'player/thumbnail_cache.dart';
import 'settings/configuration_mode_selector.dart';
import 'settings/language_selector.dart';
import 'settings/settings_view_model.dart';
import 'room/room_extensions.dart';
import 'sharing/room_view_model.dart';
import 'src/rust/api/cast_api.dart';
import 'src/rust/api/cache_api.dart' as rust_cache;
import 'src/rust/api/database_api.dart' as rust_db;
import 'src/rust/api/sharing_api.dart';
import 'src/rust/frb_generated.dart';
import 'tags/tag_view_model.dart';

void main(List<String> args) async {
  await initializeBeadline(args);
}

/// Boots the app: engine, Rust, storage, providers — then runs the widget
/// tree. Returns the provider container so callers (integration tests)
/// can drive the full pipeline without reaching into the widget tree.
Future<ProviderContainer> initializeBeadline(List<String> args) async {
  final wb = WidgetsFlutterBinding.ensureInitialized();
  FlutterNativeSplash.preserve(widgetsBinding: wb);
  MediaKit.ensureInitialized();

  await LocaleSettings.useDeviceLocale();
  try {
    final s = await SettingsStorage().loadSettings();
    final lang = s.languageCode;
    if (lang != null && lang.isNotEmpty)
      await LocaleSettings.setLocaleRaw(lang);
  } catch (_) {}

  final sub = desktop.handleSubWindowArgs(args);
  if (sub != null) {
    runApp(sub);
    return ProviderContainer();
  }

  await desktop.initDesktopWindow();
  await RustLib.init(externalLibrary: _openRustLib());

  try {
    // All program state lives in the app data directory (%APPDATA%\beadline
    // on Windows, app-private storage on Android/iOS) — never scattered into
    // Documents or other user-visible folders. Older builds wrote some files
    // to the app documents directory, so migrate them once.
    final settingsStorage = SettingsStorage();
    final appDataDir = await settingsStorage.getSettingsDirectoryPath();
    await settingsStorage.migrateFromLegacyDocuments('beadline_tags.db');
    await settingsStorage.migrateFromLegacyDocuments('rooms.json');
    await rust_db.initDatabase(dbPath: p.join(appDataDir, 'beadline_tags.db'));
    // Rendered-video cache: pass the real directory once. Later settings
    // changes only adjust limits (dir = null).
    final initialSettings = await settingsStorage.loadSettings();
    await rust_cache.cacheSetConfig(
      dir: p.join(appDataDir, 'cache', 'video'),
      enabled: initialSettings.videoCacheEnabled,
      maxBytes: BigInt.from(initialSettings.videoCacheMaxBytes),
      codec: initialSettings.videoCacheCodec == 'av1' ? 2 : 1,
    );
    castSetPreRender(
      enabled: initialSettings.videoCachePreRenderNextCount > 0,
    );
    // Persist the room (and with it its settings: display mode, lyrics mode,
    // audio mode, ...) in the app data directory so they survive app
    // restarts. Must run before the room is initialized.
    await setRoomPersistDir(dir: appDataDir);
  } catch (e) {
    debugPrint('Rust DB init failed: $e');
  }

  await ThumbnailCache.instance.initialize();

  final c = ProviderContainer();

  // Init
  await c.read(tagRepositoryProvider).initializeBuiltInTags();

  // Room
  try {
    await c
        .read(roomViewModelProvider.notifier)
        .initialize(defaultName: t.room.myRoom);
  } catch (_) {
    try {
      await c.read(roomViewModelProvider.notifier).initialize();
    } catch (_) {}
  }

  await _ensureDefaultQueue(c);

  ThumbnailCache.instance.registerHashesProvider(() async {
    final r = c.read(libraryRepositoryProvider);
    final units = await r.getAllSongUnits();
    return units
        .map((u) => u.metadata.thumbnailSourceId)
        .whereType<String>()
        .where((id) => id.length == 64)
        .toSet();
  });

  final ns = c.read(notificationServiceProvider);
  await ns.initialize();

  // Notification callbacks
  final engine = c.read(playerEngineProvider);
  final tagN = c.read(tagViewModelProvider.notifier);
  final playerN = c.read(playerViewModelProvider.notifier);
  tagN.setPlayerViewModel(playerN);

  DateTime? lastPrev, lastNext;
  const debounce = Duration(milliseconds: 500);
  ns.onPlayPause = () async => engine.currentState.isPlaying
      ? await engine.pause()
      : await engine.resume();
  ns.onPlay = () async => engine.resume();
  ns.onPause = () async => engine.pause();
  ns.onStop = () async => engine.stop();
  ns.onSeek = (ms) async => engine
      .seekTo(Duration(milliseconds: ms))
      .timeout(const Duration(seconds: 2));
  ns.onPrevious = () async {
    final n = DateTime.now();
    if (lastPrev != null && n.difference(lastPrev!) < debounce) return;
    lastPrev = n;
    await tagN.playAndMoveToPrevious();
  };
  ns.onNext = () async {
    final n = DateTime.now();
    if (lastNext != null && n.difference(lastNext!) < debounce) return;
    lastNext = n;
    await tagN.playAndMoveToNext();
  };

  await _initOnlineProviders(c);

  runApp(
    UncontrolledProviderScope(
      container: c,
      child: TranslationProvider(
        child: const RestartWidget(child: BeadlineApp()),
      ),
    ),
  );

  if (Platform.isAndroid) {
    // Never gate the first frame on the notification permission dialog.
    // On Android 13+ this opens a system prompt; awaiting it before
    // `runApp` froze boot (and integration tests) on fresh installs until
    // the prompt was answered.
    unawaited(() async {
      try {
        await c.read(permissionServiceProvider).requestNotificationPermission();
      } catch (_) {}
    }());
  }

  return c;
}

// --- Helpers ---

Future<void> _ensureDefaultQueue(ProviderContainer c) async {
  final tr = c.read(tagRepositoryProvider);
  final rn = c.read(roomViewModelProvider.notifier);
  final sr = c.read(settingsRepositoryProvider);

  // Check persisted settings first (survives app restarts), then fall back to
  // the room settings (which Rust restores from its own persistence).
  final persistedId = await sr.getActiveQueueId();
  final aq = persistedId.isNotEmpty
      ? persistedId
      : rn.effectiveSettings.activeQueueId;

  if (aq == null || aq.isEmpty) {
    final dq = await tr.createCollection(t.queue.title, isQueue: true);
    await rn.updateRoomSettings(
      rn.effectiveSettings.copyWith(activeQueueId: dq.id),
    );
    await sr.setActiveQueueId(dq.id);
  } else {
    // Sync the persisted ID back into room settings (restored from disk,
    // but keep them in lock-step with the settings mirror)
    if (rn.effectiveSettings.activeQueueId != aq) {
      await rn.updateRoomSettings(
        rn.effectiveSettings.copyWith(activeQueueId: aq),
      );
    }
    // Verify the queue tag still exists
    final active = await tr.getTag(aq);
    if (active == null) {
      final dq = await tr.createCollection(t.queue.title, isQueue: true);
      await rn.updateRoomSettings(
        rn.effectiveSettings.copyWith(activeQueueId: dq.id),
      );
      await sr.setActiveQueueId(dq.id);
    }
  }

  // The room - including lyrics/display/audio mode settings - is restored
  // from Rust-side persistence when the room initializes. Apply the
  // restored playback preferences to the player engine so songs started in
  // this session honor them (the engine itself is per-session state).
  try {
    final engine = c.read(playerEngineProvider);
    final settings = rn.effectiveSettings;
    engine.setPreferredAudioMode(
      settings.audioMode == 'accompaniment'
          ? AudioMode.accompaniment
          : AudioMode.original,
    );
    engine.setDisplayMode(
      app_display.DisplayMode.values.byName(settings.displayMode.name),
    );
  } catch (e) {
    debugPrint('Failed to apply restored room settings to engine: $e');
  }
}

Future<void> _initOnlineProviders(ProviderContainer c) async {
  try {
    final sr = c.read(settingsRepositoryProvider);
    final reg = c.read(onlineSourceProviderRegistryProvider);
    for (final p in await sr.getOnlineProviders()) {
      reg.updateProvider(p);
    }
  } catch (_) {}
}

// --- Widgets ---

class RestartWidget extends StatefulWidget {
  const RestartWidget({super.key, required this.child});
  final Widget child;
  static void restartApp(BuildContext context) =>
      context.findAncestorStateOfType<_RestartWidgetState>()?.restartApp();
  @override
  State<RestartWidget> createState() => _RestartWidgetState();
}

class _RestartWidgetState extends State<RestartWidget> {
  Key _key = UniqueKey();
  void restartApp() => setState(() => _key = UniqueKey());
  @override
  Widget build(BuildContext c) => KeyedSubtree(key: _key, child: widget.child);
}

class BeadlineApp extends ConsumerStatefulWidget {
  const BeadlineApp({super.key});
  @override
  ConsumerState<BeadlineApp> createState() => _BeadlineAppState();
}

class _BeadlineAppState extends ConsumerState<BeadlineApp>
    with WidgetsBindingObserver {
  final _setupKey = UniqueKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    super.didChangeAppLifecycleState(s);
    if (s == AppLifecycleState.resumed) {
      try {
        ref.read(notificationServiceProvider).requestAudioFocus();
      } catch (_) {}
    }
    if (s == AppLifecycleState.paused || s == AppLifecycleState.detached) {
      try {
        ref.read(playerViewModelProvider.notifier).savePlaybackStateNow();
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext c) {
    final ss = ref.watch(settingsViewModelProvider);
    final lang = ss.settings?.languageCode;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (lang != null && lang.isNotEmpty) {
        await LocaleSettings.setLocaleRaw(lang);
      } else {
        await LocaleSettings.useDeviceLocale();
      }
    });
    return MaterialApp(
      title: 'Beadline',
      debugShowCheckedModeBanner: false,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: AppLocaleUtils.supportedLocales,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: AppTheme.getThemeMode(ss.settings?.themeMode ?? 'system'),
      home: _SetupOrApp(key: _setupKey),
    );
  }
}

class _SetupOrApp extends ConsumerStatefulWidget {
  const _SetupOrApp({super.key});
  @override
  ConsumerState<_SetupOrApp> createState() => _SetupOrAppState();
}

class _SetupOrAppState extends ConsumerState<_SetupOrApp> {
  bool _showingSetup = false, _langSelected = false, _libReady = false;
  GoRouter? _router;

  GoRouter get _effectiveRouter {
    _router ??= createAppRouter(ref.container);
    return _router!;
  }

  @override
  void dispose() {
    _router?.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initLibrary());
    final sn = ref.read(settingsViewModelProvider.notifier);
    sn.setAutoDiscoverCallback(() async => _runDiscovery());
    sn.setAutoDiscoverDisabledCallback(() async => _clearEntries());
  }

  Future<void> _initLibrary() async {
    try {
      final ln = ref.read(libraryViewModelProvider.notifier);
      final fsw = ref.read(fileSystemWatcherProvider);
      final llm = ref.read(libraryLocationManagerProvider);
      final ads = ref.read(audioDiscoveryServiceProvider);
      final sr = ref.read(settingsRepositoryProvider);

      if (Platform.isAndroid) {
        final ps = ref.read(permissionServiceProvider);
        if (!await ps.hasManageExternalStorage())
          await ps.requestManageExternalStorage();
      }

      fsw.events.listen((ev) async {
        final ext = p.extension(ev.path).toLowerCase();
        const aexts = ['.mp3', '.flac', '.wav', '.aac', '.ogg', '.m4a'];
        final isAudio = aexts.contains(ext);
        final isEpf =
            ext == '.json' &&
            (p.basename(ev.path).startsWith('beadline-') ||
                p.basename(ev.path).startsWith('.beadline-'));
        final cur = await sr.loadSettings();
        if (cur.autoDiscoverAudioFiles &&
            isAudio &&
            ev.libraryLocationId != null) {
          if (ev.type == FileChangeType.created ||
              ev.type == FileChangeType.modified) {
            if (File(ev.path).existsSync()) {
              if (await ads.processAudioFile(ev.path, ev.libraryLocationId!))
                await ln.refreshAudioEntries();
            }
          } else if (ev.type == FileChangeType.deleted) {
            await ads.removeAudioFile(ev.path);
            await ln.refreshAudioEntries();
          }
        }
        if (isEpf) await ln.syncLibrary();
      });

      final locs = await llm.getLocations();
      if (locs.isEmpty) {
        if (mounted) {
          FlutterNativeSplash.remove();
          setState(() => _libReady = true);
        }
        return;
      }

      final settings = await sr.loadSettings();
      if (settings.autoDiscoverAudioFiles) {
        final lr = ref.read(libraryRepositoryProvider);
        for (final u in await lr.getTemporarySongUnits()) {
          if (u.originalFilePath != null &&
              !File(u.originalFilePath!).existsSync()) {
            await lr.deleteSongUnit(u.id);
          }
        }
        await ln.refreshAudioEntries();
      }
      await fsw.startWatching();
      if (mounted) {
        FlutterNativeSplash.remove();
        setState(() => _libReady = true);
      }
      unawaited(_runBgSync(ln, settings));
    } catch (e) {
      if (mounted) {
        FlutterNativeSplash.remove();
        setState(() => _libReady = true);
      }
    }
  }

  Future<void> _runBgSync(LibraryNotifier ln, AppSettings settings) async {
    try {
      await ln.loadAndSync();
      if (settings.autoDiscoverAudioFiles) {
        await _runDiscovery();
        await ln.cleanupTemporaryEntries();
      }
    } catch (_) {}
  }

  Future<void> _runDiscovery() async {
    try {
      final ads = ref.read(audioDiscoveryServiceProvider);
      final sr = ref.read(settingsRepositoryProvider);
      final ln = ref.read(libraryViewModelProvider.notifier);
      final s = await sr.loadSettings();
      if (s.libraryLocations.isNotEmpty) {
        await ads.discoverAudioFiles(s.libraryLocations);
        await ln.loadAndSync();
      }
    } catch (_) {}
  }

  Future<void> _clearEntries() async {
    try {
      await ref.read(libraryRepositoryProvider).deleteAllTemporarySongUnits();
      await ref.read(libraryViewModelProvider.notifier).loadAndSync();
    } catch (_) {}
  }

  Future<void> _showSetup() async {
    if (_showingSetup) return;
    setState(() => _showingSetup = true);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;
    final llm = ref.read(libraryLocationManagerProvider)..clearCache();
    final res = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (c) => LibraryLocationSetupDialog(
        libraryLocationManager: llm,
        permissionService: ref.read(permissionServiceProvider),
        onComplete: () async {
          final w = ref.read(fileSystemWatcherProvider);
          await w.startWatching();
          await w.refreshWatchers();
        },
      ),
    );
    if (mounted) setState(() => _showingSetup = false);
    if (res == true) {
      ref.read(settingsRepositoryProvider).clearCache();
      await ref.read(settingsViewModelProvider.notifier).loadSettings();
      final w = ref.read(fileSystemWatcherProvider);
      await w.startWatching();
      final ln = ref.read(libraryViewModelProvider.notifier);
      await ln.syncLibrary();
      await ln.loadAndSync();
    }
  }

  @override
  Widget build(BuildContext c) {
    final ss = ref.watch(settingsViewModelProvider);
    if (ss.isLoading)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (!(ss.settings?.isConfigured ?? false) && !_langSelected) {
      return LanguageSelector(
        onLanguageSelected: (code) async {
          await LocaleSettings.setLocaleRaw(code);
          await ref
              .read(settingsViewModelProvider.notifier)
              .setLanguageCode(code);
          await _ensureDefaultQueue(ref.container);
          await ref.read(tagViewModelProvider.notifier).reloadActiveQueue();
          setState(() => _langSelected = true);
        },
      );
    }
    if (!(ss.settings?.isConfigured ?? false)) {
      return ConfigurationModeSelector(
        onModeSelected: (m) async {
          await ref
              .read(settingsViewModelProvider.notifier)
              .completeInitialConfiguration(m);
          WidgetsBinding.instance.addPostFrameCallback((_) => _showSetup());
        },
        onSetupLibraryLocations: _showSetup,
      );
    }
    if (!_libReady) return const Scaffold();
    final router = _effectiveRouter;
    final themeMode = AppTheme.getThemeMode(ss.settings?.themeMode ?? 'system');
    return _AppShortcuts(
      router: router,
      child: MaterialApp.router(
        title: 'Beadline',
        debugShowCheckedModeBanner: false,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: AppLocaleUtils.supportedLocales,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: themeMode,
        routerConfig: router,
      ),
    );
  }
}

class _AppShortcuts extends ConsumerWidget {
  const _AppShortcuts({required this.router, required this.child});
  final GoRouter router;
  final Widget child;
  @override
  Widget build(BuildContext c, WidgetRef ref) {
    // Route keyboard shortcuts through the same facade as the on-screen
    // controls: during an active cast session they drive the receiver;
    // in a room, guests send PlaybackActions over the wire (the host
    // applies them) while the host drives the local engine; otherwise
    // plain local control. Permissions gate every action.
    return KeyboardShortcutsWrapper(
      onPlayPause: () {
        final cast = ref.read(castViewModelProvider);
        if (cast.isActive) {
          final phase = cast.phase;
          if (phase == CastPhase.connecting ||
              phase == CastPhase.connected ||
              phase == CastPhase.loading) {
            return;
          }
          final castVM = ref.read(castViewModelProvider.notifier);
          final castIsPlaying =
              phase == CastPhase.playing ||
              cast.snapshot?.playerState == CastPlayerState.playing;
          if (castIsPlaying) {
            castVM.pause();
          } else {
            castVM.play();
          }
          return;
        }
        final roomVM = ref.read(roomViewModelProvider.notifier);
        if (!roomVM.canControlPlayback) return;
        final playerVM = ref.read(playerViewModelProvider.notifier);
        roomVM.sendPlaybackAction(
          playerVM.isPlaying
              ? PlaybackActionType.pause
              : PlaybackActionType.play,
        );
      },
      onNext: () {
        if (ref.read(castViewModelProvider).isActive) return;
        final roomVM = ref.read(roomViewModelProvider.notifier);
        if (!roomVM.canSkip) return;
        roomVM.sendPlaybackAction(PlaybackActionType.next);
      },
      onPrevious: () {
        if (ref.read(castViewModelProvider).isActive) return;
        final roomVM = ref.read(roomViewModelProvider.notifier);
        if (!roomVM.canSkip) return;
        roomVM.sendPlaybackAction(PlaybackActionType.previous);
      },
      onSearch: () => router.push('/search'),
      child: child,
    );
  }
}

/// Resolve the bundled `libffi_beadline.so` for Linux desktop.
///
/// The FRB default loader does a bare `dlopen("libffi_beadline.so")`, which
/// does **not** search the install RPATH (`$ORIGIN/lib`) of the runner — so
/// `flutter run -d linux` fails with "cannot open shared object file" even
/// though the `.so` sits in `bundle/lib/`. Open it by absolute path instead.
///
/// Returns `null` on non-Linux (or if the file is missing) so callers can fall
/// back to FRB's default loader.
ExternalLibrary? _openRustLib() {
  if (!Platform.isLinux) return null;
  try {
    final exe = File(Platform.resolvedExecutable);
    final candidates = <String>[
      // Bundled: <bundle>/beadline + <bundle>/lib/libffi_beadline.so
      p.join(p.dirname(exe.path), 'lib', 'libffi_beadline.so'),
      // flutter run from project root (intermediates / plugin build)
      p.join(
        Directory.current.path,
        'build',
        'linux',
        'x64',
        'debug',
        'bundle',
        'lib',
        'libffi_beadline.so',
      ),
      p.join(
        Directory.current.path,
        'build',
        'linux',
        'x64',
        'release',
        'bundle',
        'lib',
        'libffi_beadline.so',
      ),
      // FRB default non-packaged path
      p.join(
        Directory.current.path,
        'crates',
        'ffi_beadline',
        'target',
        'release',
        'libffi_beadline.so',
      ),
    ];
    for (final path in candidates) {
      if (File(path).existsSync()) {
        return ExternalLibrary.open(path);
      }
    }
  } catch (_) {
    // Fall through to FRB default loader.
  }
  return null;
}
