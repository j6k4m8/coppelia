import 'dart:io';
import 'dart:ui';

import 'package:audio_service/audio_service.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/theme.dart';
import 'services/cache_store.dart';
import 'services/background_audio_downloads.dart';
import 'services/jellyfin_client.dart';
import 'services/menu_service.dart';
import 'services/playback_controller.dart';
import 'services/linux_audio_handler.dart';
import 'services/server_store.dart';
import 'services/settings_store.dart';
import 'services/chromecast_service.dart';
import 'state/app_state.dart';
import 'state/library_view.dart';
import 'state/theme_palette_source.dart';
import 'ui/screens/home_screen.dart';
import 'ui/screens/login_screen.dart';
import 'ui/widgets/playback_shortcuts.dart';

/// Root widget for the Coppelia application.
class CoppeliaApp extends StatelessWidget {
  /// Creates the app shell.
  const CoppeliaApp({super.key, this.appState});

  /// Optional app state override for tests.
  final AppState? appState;

  @override
  Widget build(BuildContext context) {
    if (appState == null) {
      return ChangeNotifierProvider<AppState>(
        create: (_) {
          final cacheStore =
              CacheStore(backgroundDownloads: BackgroundAudioDownloads());
          final serverStore = ServerStore();
          final playback = PlaybackController();
          final client = JellyfinClient();
          final settingsStore = SettingsStore();
          final appState = AppState(
            cacheStore: cacheStore,
            client: client,
            playback: playback,
            serverStore: serverStore,
            settingsStore: settingsStore,
            chromecast: ChromecastService.instance.isAvailable
                ? ChromecastService.instance
                : null,
          );
          if (Platform.isLinux) {
            AudioService.init(
              builder: () => LinuxAudioHandler(playback),
              config: const AudioServiceConfig(
                androidNotificationChannelId: 'com.matelsky.coppelia.audio',
                androidNotificationChannelName: 'Coppelia Playback',
              ),
            );
          }
          MenuService.initialize(
            onShowPreferences: () {
              appState.selectLibraryView(LibraryView.settings);
            },
            onTogglePlayback: () => appState.togglePlayback(),
            onNextTrack: () => appState.nextTrack(),
            onPreviousTrack: () => appState.previousTrack(),
          );
          appState.bootstrap();
          return appState;
        },
        child: const _AppShell(),
      );
    }

    return ChangeNotifierProvider<AppState>.value(
      value: appState!,
      child: const _AppShell(),
    );
  }
}

class _AppShell extends StatefulWidget {
  const _AppShell();

  @override
  State<_AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<_AppShell> with WidgetsBindingObserver {
  final _dynamicColors = GlobalKey<DynamicColorBuilderState>();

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
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _dynamicColors.currentState?.initPlatformState();
    }
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    // Block app termination until the playback engine (mpv) is fully disposed.
    // Without this, Flutter's Dart VM teardown races with the mpv core thread,
    // causing EXC_BAD_ACCESS crashes when the user quits while a song plays.
    try {
      final appState = context.read<AppState>();
      await appState.disposePlayback();
    } catch (_) {
      // If disposal fails for any reason, allow the app to exit anyway.
    }
    return AppExitResponse.exit;
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = context.select((AppState s) => s.themeMode);
    final fontFamily = context.select((AppState s) => s.fontFamily);
    final fontScale = context.select((AppState s) => s.fontScale);
    final accentColor = context.select((AppState s) => s.accentColor);
    final cornerRadiusScale =
        context.select((AppState s) => s.cornerRadiusScale);
    final useNowPlayingPalette =
        context.select((AppState s) => s.useNowPlayingPalette);
    final nowPlayingPalette =
        context.select((AppState s) => s.nowPlayingPalette);
    final useSystemPalette = context.select(
        (AppState s) => s.themePaletteSource == ThemePaletteSource.system);
    return DynamicColorBuilder(
      key: _dynamicColors,
      builder: (lightColors, darkColors) => MaterialApp(
        debugShowCheckedModeBanner: false,
        themeAnimationDuration: const Duration(milliseconds: 600),
        themeAnimationCurve: Curves.easeOutCubic,
        theme: CoppeliaTheme.lightTheme(
          fontFamily: fontFamily,
          fontScale: fontScale,
          cornerRadiusScale: cornerRadiusScale,
          accentColor: accentColor,
          nowPlayingPalette: useNowPlayingPalette ? nowPlayingPalette : null,
          systemColors: useSystemPalette ? lightColors : null,
        ),
        darkTheme: CoppeliaTheme.darkTheme(
          fontFamily: fontFamily,
          fontScale: fontScale,
          cornerRadiusScale: cornerRadiusScale,
          accentColor: accentColor,
          nowPlayingPalette: useNowPlayingPalette ? nowPlayingPalette : null,
          systemColors: useSystemPalette ? darkColors : null,
        ),
        themeMode: themeMode,
        home: const _RootRouter(),
        builder: (context, child) {
          return PlaybackShortcuts(child: child ?? const SizedBox.shrink());
        },
      ),
    );
  }
}

class _RootRouter extends StatelessWidget {
  const _RootRouter();

  @override
  Widget build(BuildContext context) {
    final isBootstrapping =
        context.select((AppState state) => state.isBootstrapping);
    final hasSession =
        context.select((AppState state) => state.session != null);
    if (isBootstrapping) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (!hasSession) {
      return const LoginScreen();
    }

    return const HomeScreen();
  }
}
