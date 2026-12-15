import 'dart:async';
import 'package:file/local.dart';
import 'package:coppelia/services/background_audio_downloads.dart';

import 'package:coppelia/models/playback_resume_state.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:coppelia/ui/screens/home_screen.dart';
import 'package:coppelia/ui/widgets/server_error_banner.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;
import 'package:just_audio/just_audio.dart';
import 'package:mocktail/mocktail.dart';

import 'package:coppelia/models/auth_session.dart';
import 'package:coppelia/models/album.dart';
import 'package:coppelia/models/artist.dart';
import 'package:coppelia/models/genre.dart';
import 'package:coppelia/models/library_stats.dart';
import 'package:coppelia/models/media_item.dart';
import 'package:coppelia/models/playlist.dart';
import 'package:coppelia/models/smart_list.dart';
import 'package:coppelia/models/cached_audio_entry.dart';
import 'package:coppelia/models/download_task.dart';
import 'package:coppelia/models/saved_server.dart';
import 'package:coppelia/models/search_results.dart';
import 'package:coppelia/models/track_status_icon_state.dart';
import 'package:coppelia/services/cache_store.dart';
import 'package:coppelia/services/chromecast_service.dart';
import 'package:coppelia/services/jellyfin_client.dart';
import 'package:coppelia/services/log_service.dart';
import 'package:coppelia/services/playback_controller.dart';
import 'package:coppelia/services/server_store.dart';
import 'package:coppelia/services/settings_store.dart';
import 'package:coppelia/state/app_state.dart';
import 'package:coppelia/state/library_view.dart';

class _MockCacheStore extends Mock implements CacheStore {}

class _MockJellyfinClient extends Mock implements JellyfinClient {}

class _MockPlaybackController extends Mock implements PlaybackController {}

class _MockChromecast extends Mock implements ChromecastService {}

class _MockServerStore extends Mock implements ServerStore {}

class _MockSettingsStore extends Mock implements SettingsStore {}

const _savedServer = SavedServer(
  id: 'server-1',
  name: 'Example',
  userId: 'user',
  userName: 'User',
  addresses: [
    ServerAddress(
      id: 'address-1',
      name: 'Example',
      url: 'https://example.com',
    ),
  ],
  activeAddressId: 'address-1',
);

const _remoteSavedServer = SavedServer(
  id: 'server-2',
  name: 'Remote',
  userId: 'remote-user',
  userName: 'Remote User',
  addresses: [
    ServerAddress(
      id: 'address-2',
      name: 'Remote',
      url: 'https://remote.example.com',
    ),
  ],
  activeAddressId: 'address-2',
);

MediaItem _track(
  String id, {
  String? title,
  String album = 'Album',
  String? albumId,
  List<String> artists = const ['Artist'],
  List<String> artistIds = const [],
}) {
  return MediaItem(
    id: id,
    title: title ?? 'Track $id',
    album: album,
    artists: artists,
    duration: const Duration(minutes: 3),
    imageUrl: null,
    streamUrl: 'https://example.com/audio/$id.mp3',
    albumId: albumId,
    artistIds: artistIds,
  );
}

Album _album(String id) {
  return Album(
    id: id,
    name: 'Album $id',
    artistName: 'Artist',
    trackCount: 1,
    imageUrl: null,
  );
}

Artist _artist(String id) {
  return Artist(
    id: id,
    name: 'Artist $id',
    albumCount: 1,
    trackCount: 1,
    imageUrl: null,
  );
}

Genre _genre(String id) {
  return Genre(
    id: id,
    name: 'Genre $id',
    trackCount: 1,
    imageUrl: null,
  );
}

SmartList _titleContainsSmartList(String value) {
  return SmartList(
    id: 'smart-$value',
    name: 'Smart $value',
    scope: SmartListScope.tracks,
    group: SmartListGroup(
      mode: SmartListGroupMode.all,
      children: [
        SmartListRuleNode(
          rule: SmartListRule(
            field: SmartListField.title,
            operatorType: SmartListOperator.contains,
            value: value,
          ),
        ),
      ],
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('coppelia/now_playing'),
      (_) async => null,
    );
    registerFallbackValue(_track('fallback'));
    registerFallbackValue(Duration.zero);
    registerFallbackValue(
      const AuthSession(
        accessToken: 'fallback-token',
        serverUrl: 'https://example.com',
        userId: 'fallback-user',
        userName: 'Fallback User',
      ),
    );
    registerFallbackValue(_savedServer);
    registerFallbackValue(<String>{});
    registerFallbackValue(<String>[]);
    registerFallbackValue(<String, String>{});
    registerFallbackValue(<MediaItem>[]);
    registerFallbackValue(<Album>[]);
    registerFallbackValue(<Artist>[]);
    registerFallbackValue(<Genre>[]);
    registerFallbackValue(<Playlist>[]);
    registerFallbackValue(
      const LibraryStats(
        trackCount: 0,
        albumCount: 0,
        artistCount: 0,
        playlistCount: 0,
      ),
    );
  });

  AppState buildState({
    required _MockCacheStore cacheStore,
    required _MockJellyfinClient client,
    required _MockPlaybackController playback,
    required _MockServerStore serverStore,
    required _MockSettingsStore settingsStore,
    ChromecastService? chromecast,
  }) {
    final storedPins = <String>{};
    when(() => cacheStore.updateOfflineSelection(any(),
        pinned: any(named: 'pinned'),
        wholeLibrary: any(named: 'wholeLibrary'))).thenAnswer((call) async {
      final tracks = call.positionalArguments[0] as List<MediaItem>;
      final keys = tracks
          .map((track) => cacheStore.audioKeyForStreamUrl(track.streamUrl))
          .toSet();
      final whole =
          Set<String>.of(await cacheStore.loadWholeLibraryPinnedAudio());
      if (call.namedArguments[#pinned] == true) {
        if (call.namedArguments[#wholeLibrary] == true) {
          whole.addAll(keys.difference(storedPins));
        } else {
          whole.removeAll(keys);
        }
        storedPins.addAll(keys);
      } else {
        storedPins.removeAll(keys);
        whole.removeAll(keys);
      }
      await cacheStore.saveWholeLibraryPinnedAudio(whole);
      return whole;
    });
    when(() => cacheStore.removeWholeLibrarySelection()).thenAnswer((_) async {
      final whole =
          Set<String>.of(await cacheStore.loadWholeLibraryPinnedAudio());
      storedPins.removeAll(whole);
      await cacheStore.saveWholeLibraryPinnedAudio({});
      return whole;
    });
    when(() => cacheStore.loadDownloadQueue()).thenAnswer((_) async => []);
    when(() => cacheStore.saveDownloadQueue(any())).thenAnswer((_) async {});
    when(() => cacheStore.cancelDownloads(streamUrl: any(named: 'streamUrl')))
        .thenAnswer((_) async {});
    when(
      () => playback.positionStream,
    ).thenAnswer((_) => const Stream<Duration>.empty());
    when(
      () => playback.durationStream,
    ).thenAnswer((_) => const Stream<Duration?>.empty());
    when(
      () => playback.playerStateStream,
    ).thenAnswer((_) => const Stream<PlayerState>.empty());
    when(
      () => playback.currentIndexStream,
    ).thenAnswer((_) => const Stream<int?>.empty());
    when(() => playback.position).thenReturn(Duration.zero);
    when(() => playback.duration).thenReturn(Duration.zero);
    when(() => playback.currentIndex).thenReturn(null);
    when(() => playback.dispose()).thenAnswer((_) async {});

    when(() => cacheStore.getMediaCacheBytes()).thenAnswer((_) async => 0);
    when(
      () => cacheStore.getPinnedMediaBytes(any()),
    ).thenAnswer((_) async => 0);
    when(
      () => cacheStore.loadCachedAudioEntries(),
    ).thenAnswer((_) async => const <CachedAudioEntry>[]);
    when(() => cacheStore.audioKeyForStreamUrl(any())).thenAnswer(
      (invocation) => invocation.positionalArguments.single as String,
    );
    when(() => cacheStore.loadPlaylists())
        .thenAnswer((_) async => const <Playlist>[]);
    when(() => cacheStore.loadFeaturedTracks())
        .thenAnswer((_) async => const <MediaItem>[]);
    when(() => cacheStore.loadAlbums())
        .thenAnswer((_) async => const <Album>[]);
    when(() => cacheStore.loadRecentlyAddedAlbums())
        .thenAnswer((_) async => const <Album>[]);
    when(() => cacheStore.loadArtists())
        .thenAnswer((_) async => const <Artist>[]);
    when(() => cacheStore.loadGenres())
        .thenAnswer((_) async => const <Genre>[]);
    when(() => cacheStore.loadFavoriteAlbums())
        .thenAnswer((_) async => const <Album>[]);
    when(() => cacheStore.loadFavoriteArtists())
        .thenAnswer((_) async => const <Artist>[]);
    when(() => cacheStore.loadFavoriteTracks())
        .thenAnswer((_) async => const <MediaItem>[]);
    when(() => cacheStore.loadRecentTracks())
        .thenAnswer((_) async => const <MediaItem>[]);
    when(() => cacheStore.loadPlayHistory())
        .thenAnswer((_) async => <MediaItem>[]);
    when(() => cacheStore.loadLibraryStats()).thenAnswer((_) async => null);
    when(() => cacheStore.loadPlaybackResumeState())
        .thenAnswer((_) async => null);
    when(() => cacheStore.loadPinnedAudio())
        .thenAnswer((_) async => <String>{});
    when(() => settingsStore.loadSmartLists())
        .thenAnswer((_) async => const <SmartList>[]);
    when(() => settingsStore.saveSidebarVisibility(any()))
        .thenAnswer((_) async {});
    when(
      () => cacheStore.savePlaybackResumeState(null),
    ).thenAnswer((_) async {});
    when(
      () => cacheStore.setPinnedAudio(any(), any()),
    ).thenAnswer((_) async {});
    when(
      () => cacheStore.setPinnedAudioItem(any(), any()),
    ).thenAnswer((_) async {});
    when(
      () => cacheStore.savePinnedAudio(any()),
    ).thenAnswer((_) async {});
    when(
      () => cacheStore.savePinnedAudioItems(any()),
    ).thenAnswer((_) async {});
    when(
      () => cacheStore.forgetPinnedAudioItems(any()),
    ).thenAnswer((_) async {});
    when(
      () => cacheStore.loadWholeLibraryPinnedAudio(),
    ).thenAnswer((_) async => <String>{});
    when(
      () => cacheStore.saveWholeLibraryPinnedAudio(any()),
    ).thenAnswer((_) async {});
    when(
      () => cacheStore.setWholeLibraryPinnedAudio(any(), any()),
    ).thenAnswer((_) async {});
    when(
      () => cacheStore.loadPinnedAudioItems(),
    ).thenAnswer((_) async => const <MediaItem>[]);
    when(
      () => cacheStore.isAudioCached(any()),
    ).thenAnswer((_) async => true);
    when(
      () => cacheStore.touchCachedAudio(any()),
    ).thenAnswer((_) async {});
    when(
      () => cacheStore.savePlaylistTracks(any(), any()),
    ).thenAnswer((_) async {});
    when(
      () => cacheStore.loadLibraryTracks(),
    ).thenAnswer((_) async => const <MediaItem>[]);
    when(
      () => cacheStore.saveLibraryTracks(any()),
    ).thenAnswer((_) async {});
    when(
      () => cacheStore.downloadAudioWithProgress(
        any(),
        headers: any(named: 'headers'),
        requiresWifi: any(named: 'requiresWifi'),
        userInitiated: any(named: 'userInitiated'),
        requirePin: any(named: 'requirePin'),
      ),
    ).thenAnswer((_) => const Stream<FileResponse>.empty());
    when(() => settingsStore.saveDownloadsPaused(any()))
        .thenAnswer((_) async {});
    when(() => cacheStore.clearScope(any())).thenAnswer((_) async {});
    when(() => settingsStore.clearSmartListsScope(any()))
        .thenAnswer((_) async {});
    when(
      () => playback.clearQueue(keepCurrent: any(named: 'keepCurrent')),
    ).thenAnswer((_) async {});
    when(() => serverStore.removeServer(any())).thenAnswer((_) async => null);
    when(() => serverStore.pendingServerRemovals())
        .thenAnswer((_) async => const <String>[]);
    when(() => serverStore.completeServerRemoval(any()))
        .thenAnswer((_) async {});

    return AppState(
      chromecast: chromecast,
      cacheStore: cacheStore,
      client: client,
      playback: playback,
      serverStore: serverStore,
      settingsStore: settingsStore,
    );
  }

  void stubSignedInRefresh({
    required _MockCacheStore cacheStore,
    required _MockJellyfinClient client,
    required _MockServerStore serverStore,
  }) {
    const session = AuthSession(
      accessToken: 'token',
      serverUrl: 'https://example.com',
      userId: 'user',
      userName: 'User',
    );
    when(
      () => client.authenticate(
        serverUrl: 'https://example.com',
        username: 'user',
        password: 'password',
      ),
    ).thenAnswer((_) async => session);
    when(
      () => serverStore.addAuthenticatedServer(
        session,
        name: any(named: 'name'),
      ),
    ).thenAnswer(
      (_) async => const StoredServerSession(
        server: _savedServer,
        session: session,
      ),
    );
    when(() => serverStore.loadServers())
        .thenAnswer((_) async => const [_savedServer]);
    when(() => client.fetchPlaylists())
        .thenAnswer((_) async => const <Playlist>[]);
    when(() => cacheStore.savePlaylists(any())).thenAnswer((_) async {});
    when(() => client.fetchLibraryStats()).thenAnswer(
      (_) async => const LibraryStats(
        trackCount: 0,
        albumCount: 0,
        artistCount: 0,
        playlistCount: 0,
      ),
    );
    when(() => cacheStore.saveLibraryStats(any())).thenAnswer((_) async {});
    when(() => client.fetchRecentlyPlayedTracks())
        .thenAnswer((_) async => const <MediaItem>[]);
    when(() => client.fetchRecentTracks())
        .thenAnswer((_) async => const <MediaItem>[]);
    when(() => cacheStore.saveRecentTracks(any())).thenAnswer((_) async {});
    when(() => cacheStore.saveFeaturedTracks(any())).thenAnswer((_) async {});
    when(() => client.fetchRecentlyAddedAlbums())
        .thenAnswer((_) async => const <Album>[]);
    when(() => cacheStore.saveRecentlyAddedAlbums(any()))
        .thenAnswer((_) async {});
    when(() => client.fetchAlbums()).thenAnswer((_) async => const <Album>[]);
    when(() => cacheStore.saveAlbums(any())).thenAnswer((_) async {});
    when(() => client.fetchArtists()).thenAnswer((_) async => const <Artist>[]);
    when(() => cacheStore.saveArtists(any())).thenAnswer((_) async {});
    when(() => client.fetchGenres()).thenAnswer((_) async => const <Genre>[]);
    when(() => cacheStore.saveGenres(any())).thenAnswer((_) async {});
    when(() => client.fetchFavoriteAlbums())
        .thenAnswer((_) async => const <Album>[]);
    when(() => cacheStore.saveFavoriteAlbums(any())).thenAnswer((_) async {});
    when(() => client.fetchFavoriteArtists())
        .thenAnswer((_) async => const <Artist>[]);
    when(() => cacheStore.saveFavoriteArtists(any())).thenAnswer((_) async {});
    when(() => client.fetchFavoriteTracks())
        .thenAnswer((_) async => const <MediaItem>[]);
    when(() => cacheStore.saveFavoriteTracks(any())).thenAnswer((_) async {});
  }

  group('AppState session', () {
    test('signIn loads and caches recently added albums', () async {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final playback = _MockPlaybackController();
      final serverStore = _MockServerStore();
      final settingsStore = _MockSettingsStore();
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: playback,
        serverStore: serverStore,
        settingsStore: settingsStore,
      );
      addTearDown(state.dispose);
      stubSignedInRefresh(
        cacheStore: cacheStore,
        client: client,
        serverStore: serverStore,
      );
      final albums = [_album('new')];
      when(() => client.fetchRecentlyAddedAlbums())
          .thenAnswer((_) async => albums);

      final signedIn = await state.signIn(
        serverUrl: 'https://example.com',
        username: 'user',
        password: 'password',
      );

      expect(signedIn, isTrue);
      expect(state.recentlyAddedAlbums, albums);
      verify(() => cacheStore.saveRecentlyAddedAlbums(albums)).called(1);
    });

    test('signIn succeeds when the optional recent album shelf fails',
        () async {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final playback = _MockPlaybackController();
      final serverStore = _MockServerStore();
      final settingsStore = _MockSettingsStore();
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: playback,
        serverStore: serverStore,
        settingsStore: settingsStore,
      );
      addTearDown(state.dispose);
      stubSignedInRefresh(
        cacheStore: cacheStore,
        client: client,
        serverStore: serverStore,
      );
      when(() => client.fetchRecentlyAddedAlbums())
          .thenThrow(StateError('unsupported sort'));

      final signedIn = await state.signIn(
        serverUrl: 'https://example.com',
        username: 'user',
        password: 'password',
      );

      expect(signedIn, isTrue);
      expect(state.recentlyAddedAlbums, isEmpty);
    });

    test('removeServer clears offline audio state for the removed account',
        () async {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final playback = _MockPlaybackController();
      final serverStore = _MockServerStore();
      final settingsStore = _MockSettingsStore();
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: playback,
        serverStore: serverStore,
        settingsStore: settingsStore,
      );
      addTearDown(state.dispose);
      stubSignedInRefresh(
        cacheStore: cacheStore,
        client: client,
        serverStore: serverStore,
      );

      final signedIn = await state.signIn(
        serverUrl: 'https://example.com',
        username: 'user',
        password: 'password',
      );
      expect(signedIn, isTrue);

      clearInteractions(client);
      await state.removeServer(_savedServer.id);

      verify(() => cacheStore.clearScope(_savedServer.id)).called(1);
      verify(() => client.clearSession()).called(1);
      verify(() => serverStore.removeServer(_savedServer.id)).called(1);
      expect(state.session, isNull);
      expect(state.pinnedAudio, isEmpty);
    });

    test('switchServer stops playback and activates scoped server data',
        () async {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final playback = _MockPlaybackController();
      final serverStore = _MockServerStore();
      final settingsStore = _MockSettingsStore();
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: playback,
        serverStore: serverStore,
        settingsStore: settingsStore,
      );
      addTearDown(state.dispose);
      stubSignedInRefresh(
        cacheStore: cacheStore,
        client: client,
        serverStore: serverStore,
      );
      when(() => serverStore.loadServers()).thenAnswer(
        (_) async => const [_savedServer, _remoteSavedServer],
      );
      const remoteSession = AuthSession(
        accessToken: 'remote-token',
        serverUrl: 'https://remote.example.com',
        userId: 'remote-user',
        userName: 'Remote User',
      );
      const remoteStored = StoredServerSession(
        server: _remoteSavedServer,
        session: remoteSession,
      );
      when(
        () => serverStore.activate('server-2', addressId: 'address-2'),
      ).thenAnswer((_) async => remoteStored);

      expect(
        await state.signIn(
          serverUrl: 'https://example.com',
          username: 'user',
          password: 'password',
        ),
        isTrue,
      );
      clearInteractions(cacheStore);
      clearInteractions(client);
      clearInteractions(playback);

      expect(
        await state.switchServer('server-2', addressId: 'address-2'),
        isTrue,
      );

      expect(state.activeServer?.id, _remoteSavedServer.id);
      expect(state.session?.accessToken, remoteSession.accessToken);
      expect(state.session?.serverUrl, remoteSession.serverUrl);
      verify(() => playback.clearQueue(keepCurrent: false)).called(1);
      verify(() => client.updateSession(remoteSession)).called(1);
      verify(() => cacheStore.activateScope(_remoteSavedServer.id)).called(1);
    });

    test('a stale refresh cannot overwrite the newly selected server',
        () async {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final playback = _MockPlaybackController();
      final serverStore = _MockServerStore();
      final settingsStore = _MockSettingsStore();
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: playback,
        serverStore: serverStore,
        settingsStore: settingsStore,
      );
      addTearDown(state.dispose);
      stubSignedInRefresh(
        cacheStore: cacheStore,
        client: client,
        serverStore: serverStore,
      );
      when(() => serverStore.loadServers()).thenAnswer(
        (_) async => const [_savedServer, _remoteSavedServer],
      );
      const remoteSession = AuthSession(
        accessToken: 'remote-token',
        serverUrl: 'https://remote.example.com',
        userId: 'remote-user',
        userName: 'Remote User',
      );
      when(
        () => serverStore.activate('server-2', addressId: 'address-2'),
      ).thenAnswer(
        (_) async => const StoredServerSession(
          server: _remoteSavedServer,
          session: remoteSession,
        ),
      );

      expect(
        await state.signIn(
          serverUrl: 'https://example.com',
          username: 'user',
          password: 'password',
        ),
        isTrue,
      );

      final oldRefresh = Completer<List<Playlist>>();
      const remotePlaylists = [
        Playlist(
          id: 'remote-playlist',
          name: 'Remote playlist',
          trackCount: 1,
          imageUrl: null,
        ),
      ];
      var requests = 0;
      when(() => client.fetchPlaylists()).thenAnswer((_) {
        requests += 1;
        return requests == 1
            ? oldRefresh.future
            : Future.value(remotePlaylists);
      });

      final staleRefresh = state.refreshLibrary();
      expect(
        await state.switchServer('server-2', addressId: 'address-2'),
        isTrue,
      );
      oldRefresh.complete(const [
        Playlist(
          id: 'old-playlist',
          name: 'Old playlist',
          trackCount: 1,
          imageUrl: null,
        ),
      ]);
      await staleRefresh;

      expect(state.activeServer?.id, _remoteSavedServer.id);
      expect(state.playlists, remotePlaylists);
    });

    test('adding an alias to another server does not switch profiles',
        () async {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final playback = _MockPlaybackController();
      final serverStore = _MockServerStore();
      final settingsStore = _MockSettingsStore();
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: playback,
        serverStore: serverStore,
        settingsStore: settingsStore,
      );
      addTearDown(state.dispose);
      stubSignedInRefresh(
        cacheStore: cacheStore,
        client: client,
        serverStore: serverStore,
      );
      when(() => serverStore.loadServers()).thenAnswer(
        (_) async => const [_savedServer, _remoteSavedServer],
      );
      const remoteSession = AuthSession(
        accessToken: 'remote-token',
        serverUrl: 'https://remote.example.com',
        userId: 'remote-user',
        userName: 'Remote User',
      );
      when(() => serverStore.sessionFor(_remoteSavedServer)).thenAnswer(
        (_) async => const StoredServerSession(
          server: _remoteSavedServer,
          session: remoteSession,
        ),
      );
      when(() => client.validateSession(any())).thenAnswer((_) async {});
      final remoteWithAlias = _remoteSavedServer.copyWith(
        addresses: const [
          ServerAddress(
            id: 'address-2',
            name: 'Remote',
            url: 'https://remote.example.com',
          ),
          ServerAddress(
            id: 'address-3',
            name: 'Office',
            url: 'https://office.example.com',
          ),
        ],
      );
      when(
        () => serverStore.addAddress(
          _remoteSavedServer.id,
          name: 'Office',
          url: 'https://office.example.com',
        ),
      ).thenAnswer((_) async => [_savedServer, remoteWithAlias]);

      expect(
        await state.signIn(
          serverUrl: 'https://example.com',
          username: 'user',
          password: 'password',
        ),
        isTrue,
      );
      clearInteractions(client);

      await state.addServerAddress(
        _remoteSavedServer.id,
        name: 'Office',
        url: 'https://office.example.com',
      );

      expect(state.activeServer?.id, _savedServer.id);
      expect(state.session?.serverUrl, 'https://example.com');
      verify(() => client.validateSession(any())).called(1);
      verifyNever(() => client.updateSession(any()));
    });
  });

  group('AppState playlist offline', () {
    test('makePlaylistAvailableOffline pins cached playlist tracks', () async {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final playback = _MockPlaybackController();
      final serverStore = _MockServerStore();
      final settingsStore = _MockSettingsStore();
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: playback,
        serverStore: serverStore,
        settingsStore: settingsStore,
      );
      addTearDown(state.dispose);

      const playlist = Playlist(
        id: 'playlist-1',
        name: 'Playlist',
        trackCount: 2,
        imageUrl: null,
      );
      final tracks = [_track('1'), _track('2')];

      when(
        () => cacheStore.loadPlaylistTracks(playlist.id),
      ).thenAnswer((_) async => tracks);

      await state.makePlaylistAvailableOffline(playlist);

      expect(state.pinnedAudio, containsAll(tracks.map((t) => t.streamUrl)));
      expect(state.downloadQueue, isEmpty);
      verifyNever(() => client.fetchPlaylistTracks(any()));
      for (final track in tracks) {
        verify(() => cacheStore.isAudioCached(track)).called(1);
        verify(() => cacheStore.touchCachedAudio(track)).called(1);
      }
    });

    test('makePlaylistAvailableOffline fetches and caches when tracks missing',
        () async {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final playback = _MockPlaybackController();
      final serverStore = _MockServerStore();
      final settingsStore = _MockSettingsStore();
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: playback,
        serverStore: serverStore,
        settingsStore: settingsStore,
      );
      addTearDown(state.dispose);

      const playlist = Playlist(
        id: 'playlist-2',
        name: 'Playlist 2',
        trackCount: 1,
        imageUrl: null,
      );
      final tracks = [_track('3')];

      when(
        () => cacheStore.loadPlaylistTracks(playlist.id),
      ).thenAnswer((_) async => const []);
      when(
        () => client.fetchPlaylistTracks(playlist.id),
      ).thenAnswer((_) async => tracks);

      await state.makePlaylistAvailableOffline(playlist);

      verify(() => client.fetchPlaylistTracks(playlist.id)).called(1);
      verify(() => cacheStore.savePlaylistTracks(playlist.id, tracks))
          .called(1);
      verify(() => cacheStore.updateOfflineSelection(tracks, pinned: true))
          .called(1);
      expect(state.pinnedAudio, contains(tracks.first.streamUrl));
    });

    test('unpinPlaylistOffline clears pinned playlist tracks', () async {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final playback = _MockPlaybackController();
      final serverStore = _MockServerStore();
      final settingsStore = _MockSettingsStore();
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: playback,
        serverStore: serverStore,
        settingsStore: settingsStore,
      );
      addTearDown(state.dispose);

      const playlist = Playlist(
        id: 'playlist-3',
        name: 'Playlist 3',
        trackCount: 2,
        imageUrl: null,
      );
      final tracks = [_track('4'), _track('5')];

      when(
        () => cacheStore.loadPlaylistTracks(playlist.id),
      ).thenAnswer((_) async => tracks);

      await state.makePlaylistAvailableOffline(playlist);
      expect(state.pinnedAudio, containsAll(tracks.map((t) => t.streamUrl)));

      await state.unpinPlaylistOffline(playlist);

      expect(state.pinnedAudio, isEmpty);
      verify(() => cacheStore.updateOfflineSelection(tracks, pinned: false))
          .called(1);
    });
  });

  group('AppState artist offline identity', () {
    const artistA = Artist(
      id: 'artist-a',
      name: 'Shared Name',
      albumCount: 1,
      trackCount: 1,
      imageUrl: null,
    );
    const artistB = Artist(
      id: 'artist-b',
      name: 'Shared Name',
      albumCount: 1,
      trackCount: 1,
      imageUrl: null,
    );

    test('offline artist discovery distinguishes artists with the same name',
        () async {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final playback = _MockPlaybackController();
      final serverStore = _MockServerStore();
      final settingsStore = _MockSettingsStore();
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: playback,
        serverStore: serverStore,
        settingsStore: settingsStore,
      );
      addTearDown(state.dispose);

      final trackB = _track(
        'artist-b-track',
        artists: const ['Shared Name'],
        artistIds: const ['artist-b'],
      );
      when(() => cacheStore.loadCachedAudioEntries()).thenAnswer(
        (_) async => [
          CachedAudioEntry(
            cacheKey: trackB.streamUrl,
            title: trackB.title,
            album: trackB.album,
            artists: trackB.artists,
            cachedAt: DateTime(2024),
            bytes: 1024,
            mediaItem: trackB,
          ),
        ],
      );
      when(() => cacheStore.loadArtistTracks(any()))
          .thenAnswer((_) async => const <MediaItem>[]);
      when(() => cacheStore.loadArtists())
          .thenAnswer((_) async => const [artistA, artistB]);

      await state.makeTrackAvailableOffline(trackB);

      expect(await state.isArtistPinned(artistA), isFalse);
      expect(await state.isArtistPinned(artistB), isTrue);
      expect(await state.loadOfflineArtists(), const [artistB]);
    });
  });

  group('AppState whole-library offline', () {
    test(
        'makeWholeLibraryAvailableOffline only tracks newly added pins in the undo set',
        () async {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final playback = _MockPlaybackController();
      final serverStore = _MockServerStore();
      final settingsStore = _MockSettingsStore();
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: playback,
        serverStore: serverStore,
        settingsStore: settingsStore,
      );
      addTearDown(state.dispose);

      var wholeLibraryPins = <String>{};
      when(
        () => cacheStore.loadWholeLibraryPinnedAudio(),
      ).thenAnswer((_) async => wholeLibraryPins);
      when(
        () => cacheStore.saveWholeLibraryPinnedAudio(any()),
      ).thenAnswer((invocation) async {
        wholeLibraryPins = Set<String>.from(
          invocation.positionalArguments.single as Set<String>,
        );
      });

      final manualTrack = _track('manual');
      final wholeLibraryTrack = _track('whole-library');
      when(
        () => cacheStore.loadCachedAudioEntries(),
      ).thenAnswer(
        (_) async => [
          CachedAudioEntry(
            cacheKey: manualTrack.streamUrl,
            title: manualTrack.title,
            album: manualTrack.album,
            artists: manualTrack.artists,
            cachedAt: DateTime(2024),
            bytes: 1024,
            mediaItem: manualTrack,
          ),
        ],
      );

      await state.makeTrackAvailableOffline(manualTrack);

      final result = await state.makeWholeLibraryAvailableOffline([
        manualTrack,
        wholeLibraryTrack,
      ]);

      expect(result.newlyPinnedCount, 1);
      expect(result.newlyQueuedCount, 1);
      expect(result.alreadyPinnedCount, 1);
      expect(wholeLibraryPins, {wholeLibraryTrack.streamUrl});
      expect(state.pinnedAudio,
          containsAll([manualTrack.streamUrl, wholeLibraryTrack.streamUrl]));
    });

    test('removeWholeLibraryOfflineSelection preserves manual pins', () async {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final playback = _MockPlaybackController();
      final serverStore = _MockServerStore();
      final settingsStore = _MockSettingsStore();
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: playback,
        serverStore: serverStore,
        settingsStore: settingsStore,
      );
      addTearDown(state.dispose);

      var wholeLibraryPins = <String>{};
      when(
        () => cacheStore.loadWholeLibraryPinnedAudio(),
      ).thenAnswer((_) async => wholeLibraryPins);
      when(
        () => cacheStore.saveWholeLibraryPinnedAudio(any()),
      ).thenAnswer((invocation) async {
        wholeLibraryPins = Set<String>.from(
          invocation.positionalArguments.single as Set<String>,
        );
      });

      final manualTrack = _track('manual');
      final wholeLibraryTrack = _track('whole-library');
      when(
        () => cacheStore.loadCachedAudioEntries(),
      ).thenAnswer(
        (_) async => [
          CachedAudioEntry(
            cacheKey: manualTrack.streamUrl,
            title: manualTrack.title,
            album: manualTrack.album,
            artists: manualTrack.artists,
            cachedAt: DateTime(2024),
            bytes: 1024,
            mediaItem: manualTrack,
          ),
        ],
      );

      await state.makeTrackAvailableOffline(manualTrack);
      await state.makeWholeLibraryAvailableOffline([
        manualTrack,
        wholeLibraryTrack,
      ]);

      final result = await state.removeWholeLibraryOfflineSelection();

      expect(result.removedTrackCount, 1);
      expect(wholeLibraryPins, isEmpty);
      expect(state.pinnedAudio, {manualTrack.streamUrl});
      expect(state.downloadQueue, isEmpty);
    });
  });

  group('AppState detail selection', () {
    test('nested details restore the artist, tracks and offline filter',
        () async {
      final cache = _MockCacheStore();
      final client = _MockJellyfinClient();
      final state = buildState(
        cacheStore: cache,
        client: client,
        playback: _MockPlaybackController(),
        serverStore: _MockServerStore(),
        settingsStore: _MockSettingsStore(),
      );
      addTearDown(state.dispose);
      final artist = _artist('maiden');
      final tracks = [_track('maiden-track')];
      final first = _album('piece-of-mind');
      final second = _album('powerslave');
      when(() => cache.loadArtistTracks(any())).thenAnswer((_) async => tracks);
      when(() => client.fetchArtistTracks(any()))
          .thenAnswer((_) async => tracks);
      when(() => cache.saveArtistTracks(any(), any())).thenAnswer((_) async {});
      when(() => cache.loadAlbumTracks(any()))
          .thenAnswer((_) async => <MediaItem>[]);
      when(() => client.fetchAlbumTracks(any()))
          .thenAnswer((_) async => <MediaItem>[]);

      await state.selectArtist(artist, offlineOnly: true);
      await state.selectAlbum(first);
      await state.selectAlbum(second);
      // Opening the same detail again must not add another Back step.
      await state.selectAlbum(second);
      state.goBack();
      expect(state.selectedAlbum, same(first));
      state.goBack();
      expect(state.selectedArtist, same(artist));
      expect(state.selectedAlbum, isNull);
      expect(state.artistTracks, tracks);
      expect(state.offlineOnlyFilter, isTrue);
      state.goBack();
      expect(state.selectedView, LibraryView.home);
      expect(state.selectedArtist, isNull);
      expect(state.canGoBack, isFalse);
    });

    void testHomeDetailBackNavigation(
      String detail,
      Future<void> Function(AppState state) select,
      bool Function(AppState state) isSelected,
    ) {
      test('$detail opened from Home returns to Home', () async {
        final cacheStore = _MockCacheStore();
        final client = _MockJellyfinClient();
        final playback = _MockPlaybackController();
        final serverStore = _MockServerStore();
        final settingsStore = _MockSettingsStore();
        final state = buildState(
          cacheStore: cacheStore,
          client: client,
          playback: playback,
          serverStore: serverStore,
          settingsStore: settingsStore,
        );
        addTearDown(state.dispose);

        when(() => cacheStore.loadPlaylistTracks(any()))
            .thenAnswer((_) async => const <MediaItem>[]);
        when(() => client.fetchPlaylistTracks(any()))
            .thenAnswer((_) async => const <MediaItem>[]);
        when(() => cacheStore.loadAlbumTracks(any()))
            .thenAnswer((_) async => const <MediaItem>[]);
        when(() => client.fetchAlbumTracks(any()))
            .thenAnswer((_) async => const <MediaItem>[]);
        when(() => cacheStore.loadArtistTracks(any()))
            .thenAnswer((_) async => const <MediaItem>[]);
        when(() => client.fetchArtistTracks(any()))
            .thenAnswer((_) async => const <MediaItem>[]);
        when(() => cacheStore.saveArtistTracks(any(), any()))
            .thenAnswer((_) async {});
        when(() => cacheStore.loadGenreTracks(any()))
            .thenAnswer((_) async => const <MediaItem>[]);
        when(() => client.fetchGenreTracks(any()))
            .thenAnswer((_) async => const <MediaItem>[]);
        when(() => cacheStore.saveGenreTracks(any(), any()))
            .thenAnswer((_) async {});

        await select(state);

        expect(isSelected(state), isTrue);
        expect(state.canGoBack, isTrue);
        state.goBack();
        expect(state.selectedView, LibraryView.home);
        expect(state.selectedPlaylist, isNull);
        expect(state.selectedSmartList, isNull);
        expect(state.selectedAlbum, isNull);
        expect(state.selectedArtist, isNull);
        expect(state.selectedGenre, isNull);
        expect(state.canGoBack, isFalse);
      });
    }

    testHomeDetailBackNavigation(
      'playlist',
      (state) => state.selectPlaylist(
        const Playlist(
          id: 'playlist-back',
          name: 'Playlist',
          trackCount: 1,
          imageUrl: null,
        ),
      ),
      (state) => state.selectedPlaylist != null,
    );
    testHomeDetailBackNavigation(
      'Smart List',
      (state) => state.selectSmartList(_titleContainsSmartList('Needle')),
      (state) => state.selectedSmartList != null,
    );
    testHomeDetailBackNavigation(
      'album',
      (state) => state.selectAlbum(_album('back')),
      (state) => state.selectedAlbum != null,
    );
    testHomeDetailBackNavigation(
      'artist',
      (state) => state.selectArtist(_artist('back')),
      (state) => state.selectedArtist != null,
    );
    testHomeDetailBackNavigation(
      'genre',
      (state) => state.selectGenre(_genre('back')),
      (state) => state.selectedGenre != null,
    );

    const searchResults = SearchResults(
      tracks: [],
      albums: [],
    );

    /// Builds a state with empty detail loads and a stubbed server search.
    ({AppState state, _MockCacheStore cacheStore, _MockJellyfinClient client})
        buildSearchState() {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final settings = _MockSettingsStore();
      when(() => settings.saveOfflineMode(any())).thenAnswer((_) async {});
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: _MockPlaybackController(),
        serverStore: _MockServerStore(),
        settingsStore: settings,
      );
      addTearDown(state.dispose);
      when(() => cacheStore.loadPlaylistTracks(any()))
          .thenAnswer((_) async => const <MediaItem>[]);
      when(() => client.fetchPlaylistTracks(any()))
          .thenAnswer((_) async => const <MediaItem>[]);
      when(() => cacheStore.loadAlbumTracks(any()))
          .thenAnswer((_) async => const <MediaItem>[]);
      when(() => client.fetchAlbumTracks(any()))
          .thenAnswer((_) async => const <MediaItem>[]);
      when(() => cacheStore.loadArtistTracks(any()))
          .thenAnswer((_) async => const <MediaItem>[]);
      when(() => client.fetchArtistTracks(any()))
          .thenAnswer((_) async => const <MediaItem>[]);
      when(() => cacheStore.saveArtistTracks(any(), any()))
          .thenAnswer((_) async {});
      when(() => cacheStore.loadGenreTracks(any()))
          .thenAnswer((_) async => const <MediaItem>[]);
      when(() => client.fetchGenreTracks(any()))
          .thenAnswer((_) async => const <MediaItem>[]);
      when(() => cacheStore.saveGenreTracks(any(), any()))
          .thenAnswer((_) async {});
      when(() => client.searchLibrary(any()))
          .thenAnswer((_) async => searchResults);
      return (state: state, cacheStore: cacheStore, client: client);
    }

    test('Back during an offline switch restores only downloaded results',
        () async {
      final (:state, :cacheStore, :client) = buildSearchState();
      final album = _album('local');
      final track = _track('local', albumId: album.id);
      when(() => client.searchLibrary('test')).thenAnswer((_) async =>
          SearchResults(
              tracks: [_track('remote'), track],
              albums: [album, _album('remote')]));
      when(() => cacheStore.loadPinnedAudio())
          .thenAnswer((_) async => {track.streamUrl});
      when(() => cacheStore.loadCachedAudioEntries()).thenAnswer((_) async => [
            CachedAudioEntry(
                cacheKey: track.streamUrl,
                title: track.title,
                album: track.album,
                artists: track.artists,
                cachedAt: DateTime(2026),
                bytes: 1,
                mediaItem: track),
          ]);
      await state.refreshMediaCacheBytes();
      await state.searchLibrary('test');
      await state.selectAlbum(album);
      final switching = state.setOfflineMode(true);
      state.goBack();
      expect(state.searchResults, isNull);
      await switching;
      expect(state.searchQuery, 'test');
      expect(state.searchResults!.tracks, [track]);
      expect(state.searchResults!.albums, [album]);
      verify(() => client.searchLibrary('test')).called(1);
    });

    void expectSearchRestored(AppState state, String query) {
      expect(state.isSearching, isTrue);
      expect(state.searchQuery, query);
      expect(state.searchResults, same(searchResults));
      expect(state.isSearchLoading, isFalse);
      expect(state.searchRestoredFromHistory, isTrue);
    }

    void testSearchDetailBackNavigation(
      String detail,
      Future<void> Function(AppState state) select,
      bool Function(AppState state) isSelected,
    ) {
      test('$detail opened from search returns to the search results',
          () async {
        final (:state, cacheStore: _, :client) = buildSearchState();

        await state.searchLibrary('needle');
        await select(state);

        expect(isSelected(state), isTrue);
        expect(state.isSearching, isFalse);
        expect(state.searchQuery, isEmpty);
        state.goBack();
        expectSearchRestored(state, 'needle');
        expect(isSelected(state), isFalse);
        expect(state.selectedView, LibraryView.home);
        // The results come from history, not from a second request.
        verify(() => client.searchLibrary('needle')).called(1);

        // Back from the restored search leaves search for the screen beneath.
        state.goBack();
        expect(state.isSearching, isFalse);
        expect(state.searchQuery, isEmpty);
        expect(state.selectedView, LibraryView.home);
        expect(state.canGoBack, isFalse);
        verifyNever(() => client.searchLibrary(any()));
      });
    }

    testSearchDetailBackNavigation(
      'playlist',
      (state) => state.selectPlaylist(
        const Playlist(
          id: 'playlist-search',
          name: 'Playlist',
          trackCount: 1,
          imageUrl: null,
        ),
      ),
      (state) => state.selectedPlaylist != null,
    );
    testSearchDetailBackNavigation(
      'Smart List',
      (state) => state.selectSmartList(_titleContainsSmartList('Needle')),
      (state) => state.selectedSmartList != null,
    );
    testSearchDetailBackNavigation(
      'album',
      (state) => state.selectAlbum(_album('search')),
      (state) => state.selectedAlbum != null,
    );
    testSearchDetailBackNavigation(
      'artist',
      (state) => state.selectArtist(_artist('search')),
      (state) => state.selectedArtist != null,
    );
    testSearchDetailBackNavigation(
      'genre',
      (state) => state.selectGenre(_genre('search')),
      (state) => state.selectedGenre != null,
    );

    test('Go to artist from a search result returns to the search results',
        () async {
      final (:state, :cacheStore, :client) = buildSearchState();
      final artist = _artist('by-id');
      when(() => cacheStore.loadArtists()).thenAnswer((_) async => [artist]);
      when(() => client.fetchArtists()).thenAnswer((_) async => [artist]);
      when(() => cacheStore.saveArtists(any())).thenAnswer((_) async {});

      await state.searchLibrary('needle');
      await state.selectArtistById(artist.id);

      expect(state.selectedArtist?.id, artist.id);
      expect(state.isSearching, isFalse);
      state.goBack();
      expectSearchRestored(state, 'needle');
      expect(state.selectedArtist, isNull);
    });

    test('search opened over an artist returns to search, then the artist',
        () async {
      final (:state, cacheStore: _, client: _) = buildSearchState();
      final artist = _artist('under-search');
      final album = _album('from-search');

      await state.selectArtist(artist);
      state.requestSearchFocus();
      await state.searchLibrary('needle');
      await state.selectAlbum(album);
      expect(state.selectedAlbum, same(album));

      state.goBack();
      expectSearchRestored(state, 'needle');
      expect(state.selectedArtist, same(artist));
      expect(state.selectedAlbum, isNull);

      state.goBack();
      expect(state.isSearching, isFalse);
      expect(state.selectedArtist, same(artist));

      state.goBack();
      expect(state.selectedArtist, isNull);
      expect(state.selectedView, LibraryView.home);
      expect(state.canGoBack, isFalse);
    });

    test('history keeps entries that differ only by search query', () async {
      final (:state, cacheStore: _, client: _) = buildSearchState();
      final artist = _artist('same');

      await state.selectArtist(artist);
      await state.searchLibrary('first');
      await state.selectArtist(artist);
      // The same search again must not add another Back step.
      await state.searchLibrary('first');
      await state.selectArtist(artist);
      await state.searchLibrary('second');
      await state.selectArtist(artist);

      state.goBack();
      expectSearchRestored(state, 'second');
      state.goBack();
      expect(state.isSearching, isFalse);
      state.goBack();
      expectSearchRestored(state, 'first');
      expect(state.selectedArtist, same(artist));
      state.goBack();
      expect(state.isSearching, isFalse);
      expect(state.selectedArtist, same(artist));
      state.goBack();
      expect(state.selectedArtist, isNull);
      expect(state.selectedView, LibraryView.home);
      expect(state.canGoBack, isFalse);
    });

    test('playlist opened from a list returns to that list', () async {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final playback = _MockPlaybackController();
      final serverStore = _MockServerStore();
      final settingsStore = _MockSettingsStore();
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: playback,
        serverStore: serverStore,
        settingsStore: settingsStore,
      );
      addTearDown(state.dispose);
      const playlist = Playlist(
        id: 'playlist-list-back',
        name: 'Playlist',
        trackCount: 1,
        imageUrl: null,
      );
      when(() => cacheStore.loadPlaylistTracks(playlist.id))
          .thenAnswer((_) async => const <MediaItem>[]);
      when(() => client.fetchPlaylistTracks(playlist.id))
          .thenAnswer((_) async => const <MediaItem>[]);

      state.selectLibraryView(LibraryView.homePlaylists);
      await state.selectPlaylist(playlist);
      state.goBack();

      expect(state.selectedView, LibraryView.homePlaylists);
      expect(state.selectedPlaylist, isNull);
      expect(state.canGoBack, isTrue);
      state.goBack();
      expect(state.selectedView, LibraryView.home);
      expect(state.canGoBack, isFalse);
    });

    test('selectAlbum clears playlist detail state', () async {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final playback = _MockPlaybackController();
      final serverStore = _MockServerStore();
      final settingsStore = _MockSettingsStore();
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: playback,
        serverStore: serverStore,
        settingsStore: settingsStore,
      );
      addTearDown(state.dispose);

      const playlist = Playlist(
        id: 'playlist-detail',
        name: 'Playlist',
        trackCount: 1,
        imageUrl: null,
      );
      final playlistTracks = [_track('playlist-track')];
      final album = _album('target');
      final albumTracks = [_track('album-track')];

      when(
        () => cacheStore.loadPlaylistTracks(playlist.id),
      ).thenAnswer((_) async => playlistTracks);
      when(
        () => client.fetchPlaylistTracks(playlist.id),
      ).thenAnswer((_) async => playlistTracks);
      when(
        () => cacheStore.loadAlbumTracks(album.id),
      ).thenAnswer((_) async => const <MediaItem>[]);
      when(
        () => client.fetchAlbumTracks(album.id),
      ).thenAnswer((_) async => albumTracks);
      when(
        () => cacheStore.saveAlbumTracks(album.id, albumTracks),
      ).thenAnswer((_) async {});

      await state.selectPlaylist(playlist);
      expect(state.selectedPlaylist, playlist);
      expect(state.playlistTracks, playlistTracks);

      await state.selectAlbum(album);

      expect(state.selectedPlaylist, isNull);
      expect(state.playlistTracks, isEmpty);
      expect(state.selectedAlbum, album);
      expect(state.albumTracks, albumTracks);
    });

    test('late album fetch cannot overwrite newer album selection', () async {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final playback = _MockPlaybackController();
      final serverStore = _MockServerStore();
      final settingsStore = _MockSettingsStore();
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: playback,
        serverStore: serverStore,
        settingsStore: settingsStore,
      );
      addTearDown(state.dispose);

      final firstAlbum = _album('first');
      final secondAlbum = _album('second');
      final firstTracks = [_track('first-track')];
      final secondTracks = [_track('second-track')];
      final firstFetch = Completer<List<MediaItem>>();
      final secondFetch = Completer<List<MediaItem>>();

      when(
        () => cacheStore.loadAlbumTracks(firstAlbum.id),
      ).thenAnswer((_) async => const <MediaItem>[]);
      when(
        () => cacheStore.loadAlbumTracks(secondAlbum.id),
      ).thenAnswer((_) async => const <MediaItem>[]);
      when(
        () => client.fetchAlbumTracks(firstAlbum.id),
      ).thenAnswer((_) => firstFetch.future);
      when(
        () => client.fetchAlbumTracks(secondAlbum.id),
      ).thenAnswer((_) => secondFetch.future);
      when(
        () => cacheStore.saveAlbumTracks(secondAlbum.id, secondTracks),
      ).thenAnswer((_) async {});

      final firstSelection = state.selectAlbum(firstAlbum);
      await Future<void>.delayed(Duration.zero);

      final secondSelection = state.selectAlbum(secondAlbum);
      secondFetch.complete(secondTracks);
      await secondSelection;

      firstFetch.complete(firstTracks);
      await firstSelection;

      expect(state.selectedAlbum, secondAlbum);
      expect(state.albumTracks, secondTracks);
    });

    test('selectAlbum uses the cached library snapshot when refresh fails',
        () async {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final playback = _MockPlaybackController();
      final serverStore = _MockServerStore();
      final settingsStore = _MockSettingsStore();
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: playback,
        serverStore: serverStore,
        settingsStore: settingsStore,
      );
      addTearDown(state.dispose);

      final album = _album('target');
      final cachedTrack = _track(
        'cached-track',
        album: album.name,
        albumId: album.id,
      );
      when(
        () => cacheStore.loadAlbumTracks(album.id),
      ).thenAnswer((_) async => const <MediaItem>[]);
      when(
        () => cacheStore.loadLibraryTracks(),
      ).thenAnswer((_) async => [cachedTrack]);
      when(
        () => client.fetchAlbumTracks(album.id),
      ).thenThrow(StateError('server unavailable'));

      await state.selectAlbum(album);

      expect(state.albumTracks, [cachedTrack]);
    });
  });

  test('whole-library preview counts cached audio using its scoped key',
      () async {
    final cacheStore = _MockCacheStore();
    final client = _MockJellyfinClient();
    final playback = _MockPlaybackController();
    final serverStore = _MockServerStore();
    final settingsStore = _MockSettingsStore();
    final state = buildState(
      cacheStore: cacheStore,
      client: client,
      playback: playback,
      serverStore: serverStore,
      settingsStore: settingsStore,
    );
    addTearDown(state.dispose);
    stubSignedInRefresh(
      cacheStore: cacheStore,
      client: client,
      serverStore: serverStore,
    );
    final track = _track('cached');
    const key = 'server-1:audio:cached';
    when(() => cacheStore.audioKeyForStreamUrl(track.streamUrl))
        .thenReturn(key);
    when(() => client.buildStreamUrl(
        itemId: track.id,
        userId: any(named: 'userId'))).thenReturn(track.streamUrl);
    when(() => client.fetchLibraryTracks(startIndex: 0, limit: 100))
        .thenAnswer((_) async => [track]);
    when(() => cacheStore.loadCachedAudioEntries()).thenAnswer((_) async => [
          CachedAudioEntry(
            cacheKey: key,
            title: track.title,
            album: track.album,
            artists: track.artists,
            cachedAt: DateTime(2026),
            bytes: 123456,
            mediaItem: track,
          ),
        ]);
    expect(
        await state.signIn(
          serverUrl: 'https://example.com',
          username: 'user',
          password: 'password',
        ),
        isTrue);

    final preview = await state.prepareWholeLibraryOfflinePreview();

    expect(preview, isNotNull);
    expect(preview!.cachedTrackCount, 1);
    expect(preview.estimatedTotalBytes, 123456);
    expect(preview.estimatedRemainingBytes, 0);
  });

  group('AppState smart lists', () {
    test('selectSmartList evaluates tracks beyond the first library page',
        () async {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final playback = _MockPlaybackController();
      final serverStore = _MockServerStore();
      final settingsStore = _MockSettingsStore();
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: playback,
        serverStore: serverStore,
        settingsStore: settingsStore,
      );
      addTearDown(state.dispose);
      stubSignedInRefresh(
        cacheStore: cacheStore,
        client: client,
        serverStore: serverStore,
      );

      final firstPage = List.generate(
        100,
        (index) => _track('page-1-$index'),
      );
      final match = _track('target', title: 'Needle Track');
      final secondPage = [match];
      final smartList = _titleContainsSmartList('Needle');

      when(
        () => client.fetchLibraryTracks(startIndex: 0, limit: 100),
      ).thenAnswer((_) async => firstPage);
      when(
        () => client.fetchLibraryTracks(startIndex: 100, limit: 100),
      ).thenAnswer((_) async => secondPage);

      await state.signIn(
        serverUrl: 'https://example.com',
        username: 'user',
        password: 'password',
      );

      await state.selectSmartList(smartList);

      expect(state.smartListTracks, [match]);
      final captured = verify(
        () => cacheStore.saveLibraryTracks(captureAny()),
      ).captured.single as List<MediaItem>;
      expect(captured, [...firstPage, ...secondPage]);
    });

    test('selectSmartList can build from cached library snapshot', () async {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final playback = _MockPlaybackController();
      final serverStore = _MockServerStore();
      final settingsStore = _MockSettingsStore();
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: playback,
        serverStore: serverStore,
        settingsStore: settingsStore,
      );
      addTearDown(state.dispose);

      final match = _track('cached-target', title: 'Cached Needle');
      final smartList = _titleContainsSmartList('Needle');
      when(
        () => cacheStore.loadLibraryTracks(),
      ).thenAnswer((_) async => [match]);

      await state.selectSmartList(smartList);

      expect(state.smartListTracks, [match]);
      verifyNever(
        () => client.fetchLibraryTracks(
          startIndex: any(named: 'startIndex'),
          limit: any(named: 'limit'),
        ),
      );
    });
  });

  group('AppState track status icons', () {
    test('returns downloaded for pinned tracks with no queue entry', () async {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final playback = _MockPlaybackController();
      final serverStore = _MockServerStore();
      final settingsStore = _MockSettingsStore();
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: playback,
        serverStore: serverStore,
        settingsStore: settingsStore,
      );
      addTearDown(state.dispose);

      final track = _track('status-downloaded');
      when(() => cacheStore.isAudioCached(track)).thenAnswer((_) async => true);

      await state.makeTrackAvailableOffline(track);

      expect(
        state.trackStatusForStreamUrl(track.streamUrl),
        TrackStatusIconState.downloaded,
      );
    });

    test('returns inQueue while download is queued', () async {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final playback = _MockPlaybackController();
      final serverStore = _MockServerStore();
      final settingsStore = _MockSettingsStore();
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: playback,
        serverStore: serverStore,
        settingsStore: settingsStore,
      );
      addTearDown(state.dispose);

      final track = _track('status-queued');
      when(() => cacheStore.isAudioCached(track))
          .thenAnswer((_) async => false);
      await state.setDownloadsPaused(true);
      await state.makeTrackAvailableOffline(track);

      expect(
        state.trackStatusForStreamUrl(track.streamUrl),
        TrackStatusIconState.inQueue,
      );
      expect(state.downloadQueue, hasLength(1));
      expect(state.downloadQueue.single.status, DownloadStatus.queued);
    });

    test('returns none when latest queue status is failed', () async {
      final cacheStore = _MockCacheStore();
      final client = _MockJellyfinClient();
      final playback = _MockPlaybackController();
      final serverStore = _MockServerStore();
      final settingsStore = _MockSettingsStore();
      final state = buildState(
        cacheStore: cacheStore,
        client: client,
        playback: playback,
        serverStore: serverStore,
        settingsStore: settingsStore,
      );
      addTearDown(state.dispose);

      final track = _track('status-failed');
      when(() => cacheStore.isAudioCached(track))
          .thenAnswer((_) async => false);
      when(
        () => cacheStore.downloadAudioWithProgress(
          track,
          headers: any(named: 'headers'),
          requiresWifi: any(named: 'requiresWifi'),
          userInitiated: any(named: 'userInitiated'),
          requirePin: any(named: 'requirePin'),
        ),
      ).thenAnswer(
          (_) => Stream<FileResponse>.error(Exception('download failed')));

      await state.makeTrackAvailableOffline(track);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(state.downloadQueue, hasLength(1));
      expect(state.downloadQueue.single.status, DownloadStatus.failed);
      expect(
        state.trackStatusForStreamUrl(track.streamUrl),
        TrackStatusIconState.none,
      );
    });
  });
  Future<
          ({
            AppState state,
            _MockCacheStore cache,
            _MockJellyfinClient client,
            _MockServerStore servers,
            JellyfinClient runtime,
            VoidCallback dispose,
            _MockPlaybackController playback
          })>
      buildServerRaceState(
          {http.Client? httpClient, ChromecastService? chromecast}) async {
    final cache = _MockCacheStore();
    final client = _MockJellyfinClient();
    final playback = _MockPlaybackController();
    final servers = _MockServerStore();
    final settings = _MockSettingsStore();
    when(() => settings.saveOfflineMode(any())).thenAnswer((_) async {});
    final state = buildState(
        chromecast: chromecast,
        cacheStore: cache,
        client: client,
        playback: playback,
        serverStore: servers,
        settingsStore: settings);
    var disposed = false;
    void dispose() {
      if (disposed) return;
      disposed = true;
      state.dispose();
    }

    addTearDown(dispose);
    stubSignedInRefresh(
        cacheStore: cache, client: client, serverStore: servers);
    final runtime = JellyfinClient(httpClient: httpClient);
    when(() => client.updateSession(any())).thenAnswer((call) {
      runtime.updateSession(call.positionalArguments.single as AuthSession);
    });
    when(() => client.authorizationHeaders)
        .thenAnswer((_) => runtime.authorizationHeaders);
    when(() => client.buildStreamUrl(
            itemId: any(named: 'itemId'), userId: any(named: 'userId')))
        .thenAnswer((call) => runtime.buildStreamUrl(
            itemId: call.namedArguments[#itemId] as String,
            userId: call.namedArguments[#userId] as String));
    when(() => servers.loadServers())
        .thenAnswer((_) async => [_savedServer, _remoteSavedServer]);
    when(() => servers.activate('server-2', addressId: 'address-2')).thenAnswer(
        (_) async => const StoredServerSession(
            server: _remoteSavedServer,
            session: AuthSession(
                accessToken: 'remote-token',
                serverUrl: 'https://remote.example.com',
                userId: 'remote-user',
                userName: 'Remote User')));
    expect(
        await state.signIn(
            serverUrl: 'https://example.com',
            username: 'user',
            password: 'password'),
        isTrue);
    return (
      state: state,
      cache: cache,
      client: client,
      servers: servers,
      runtime: runtime,
      dispose: dispose,
      playback: playback
    );
  }

  testWidgets('editing invalidates old results and Clear cancels the debounce',
      (tester) async {
    await tester.runAsync(() => LogService.instance);
    final h = await buildServerRaceState();
    final hits = SearchResults(albums: [_album('iron')]);
    when(() => h.client.searchLibrary('iron')).thenAnswer((_) async => hits);
    await h.state.setSidebarWidth(310, persist: false);
    h.state.requestSearchFocus();
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: h.state,
      child: const MaterialApp(home: HomeScreen()),
    ));
    final field = find.byType(TextField);
    await tester.enterText(field, 'iron');
    await tester.pump(const Duration(milliseconds: 300));
    expect(h.state.searchResults, same(hits));
    await tester.enterText(field, 'iron maiden');
    await tester.pump();
    expect(h.state.searchResults, isNull);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pump(const Duration(milliseconds: 300));
    expect(h.state.searchQuery, isEmpty);
    verifyNever(() => h.client.searchLibrary('iron maiden'));
    await tester.pumpWidget(const SizedBox.shrink());
    h.dispose();
  });

  test('Back restores search without reloading the Albums screen', () async {
    final h = await buildServerRaceState();
    final album = _album('needle');
    final hits = SearchResults(albums: [album]);
    when(() => h.client.searchLibrary('needle')).thenAnswer((_) async => hits);
    when(() => h.cache.loadAlbumTracks(album.id)).thenAnswer((_) async => []);
    when(() => h.client.fetchAlbumTracks(album.id)).thenAnswer((_) async => []);
    h.state.selectLibraryView(LibraryView.albums);
    await h.state.searchLibrary('needle');
    await h.state.selectAlbum(album);
    clearInteractions(h.cache);
    h.state.goBack();
    expect(h.state.searchResults, same(hits));
    verifyNever(() => h.cache.loadAlbums());
    h.state.goBack();
    expect(h.state.selectedView, LibraryView.albums);
  });

  test('old track browse must not populate the new profile', () async {
    final h = await buildServerRaceState();
    final response = Completer<List<MediaItem>>();
    when(() => h.client.fetchLibraryTracks(
        startIndex: any(named: 'startIndex'),
        limit: any(named: 'limit'))).thenAnswer((_) => response.future);
    String? scope;
    when(() => h.cache.activateScope(any())).thenAnswer(
        (call) => scope = call.positionalArguments.single as String?);
    final saved = <String>[];
    when(() => h.cache.saveLibraryTracks(any())).thenAnswer((call) async {
      saved.add(
          '$scope:${(call.positionalArguments.single as List<MediaItem>).map((t) => t.id).join(',')}');
    });
    final pending = h.state.loadLibraryTracks();
    expect(
        await h.state.switchServer('server-2', addressId: 'address-2'), isTrue);
    response.complete([_track('old-server-track')]);
    await pending;
    expect(h.state.libraryTracks, isEmpty,
        reason: 'Late A results must not appear in B.');
    expect(saved, isEmpty);
  });

  test('pending cache lookup must not send B token to A', () async {
    final h = await buildServerRaceState();
    final lookupStarted = Completer<void>();
    final cacheLookup = Completer<bool>();
    when(() => h.cache.isAudioCached(any())).thenAnswer((_) {
      if (!lookupStarted.isCompleted) lookupStarted.complete();
      return cacheLookup.future;
    });
    await h.state.setDownloadsPaused(true);
    final pin = h.state.makeTrackAvailableOffline(_track('old-server-track'));
    await lookupStarted.future;
    expect(
        await h.state.switchServer('server-2', addressId: 'address-2'), isTrue);
    cacheLookup.complete(false);
    await pin;
    final requests = <({String url, Map<String, String>? headers})>[];
    when(() => h.cache.downloadAudioWithProgress(any(),
        headers: any(named: 'headers'),
        requiresWifi: any(named: 'requiresWifi'),
        userInitiated: any(named: 'userInitiated'),
        requirePin: any(named: 'requirePin'))).thenAnswer((call) {
      requests.add((
        url: (call.positionalArguments.single as MediaItem).streamUrl,
        headers: call.namedArguments[#headers] as Map<String, String>?
      ));
      return const Stream<FileResponse>.empty();
    });
    await h.state.setDownloadsPaused(false);
    expect(h.state.downloadQueue, isEmpty);
    await Future<void>.delayed(Duration.zero);
    expect(requests, isEmpty,
        reason: 'The A request must be cancelled when B is activated.');
  });

  test('removing A must not override a later switch to C', () async {
    final h = await buildServerRaceState();
    const third = SavedServer(
        id: 'server-3',
        name: 'Third',
        userId: 'third-user',
        userName: 'Third',
        addresses: [
          ServerAddress(
              id: 'address-3', name: 'Third', url: 'https://third.example.com')
        ],
        activeAddressId: 'address-3');
    const thirdSession = AuthSession(
        accessToken: 'third-token',
        serverUrl: 'https://third.example.com',
        userId: 'third-user',
        userName: 'Third');
    when(() => h.servers.activate('server-3', addressId: 'address-3'))
        .thenAnswer((_) async =>
            const StoredServerSession(server: third, session: thirdSession));
    when(() => h.servers.loadServers())
        .thenAnswer((_) async => [_savedServer, _remoteSavedServer, third]);
    final removalStarted = Completer<void>();
    final removed = Completer<StoredServerSession?>();
    when(() => h.servers.removeServer('server-1')).thenAnswer((_) {
      removalStarted.complete();
      return removed.future;
    });
    final pending = h.state.removeServer('server-1');
    await removalStarted.future;
    expect(
        await h.state.switchServer('server-3', addressId: 'address-3'), isTrue);
    removed.complete(const StoredServerSession(
        server: _remoteSavedServer,
        session: AuthSession(
            accessToken: 'remote-token',
            serverUrl: 'https://remote.example.com',
            userId: 'remote-user',
            userName: 'Remote User')));
    await pending;
    expect(h.state.activeServer!.id, 'server-3');
  });

  test('restoring playback keeps the full queue, index and position', () async {
    final h = await buildServerRaceState();
    final queue = [_track('previous'), _track('current'), _track('next')];
    when(() => h.cache.loadPlaybackResumeState()).thenAnswer(
      (_) async => PlaybackResumeState(
        track: queue[1],
        queue: queue,
        currentIndex: 1,
        position: const Duration(seconds: 42),
      ),
    );
    await h.state.switchServer('server-2', addressId: 'address-2');
    expect(h.state.queue.map((item) => item.id), [
      'previous',
      'current',
      'next',
    ]);
    expect(h.state.nowPlaying?.id, 'current');
    final call = verify(
      () => h.playback.setQueue(
        captureAny(),
        startIndex: 1,
        startPosition: const Duration(seconds: 42),
        cacheStore: any(named: 'cacheStore'),
        headers: any(named: 'headers'),
      ),
    ).captured.single as List<MediaItem>;
    expect(
      call.map((item) => Uri.parse(item.streamUrl).host),
      everyElement('remote.example.com'),
    );
  });
  for (final (scenario, rejected, connecting) in [
    ('receiver accepts', false, false),
    ('receiver rejects', true, false),
    ('receiver connects during local queue preparation', false, true),
  ]) {
    test('browsing to a track never starts local audio when casting: $scenario',
        () async {
      final cast = _MockChromecast();
      when(() => cast.isConnected).thenReturn(false);
      final h = await buildServerRaceState(chromecast: cast);
      final old = _track('on-speaker');
      when(() => h.cache.loadPlaybackResumeState()).thenAnswer((_) async =>
          PlaybackResumeState(
              track: old,
              queue: [old],
              currentIndex: 0,
              position: Duration.zero));
      await h.state.switchServer('server-2', addressId: 'address-2');
      clearInteractions(h.playback);
      when(() => h.playback.processingState).thenReturn(ProcessingState.ready);
      when(() => h.cache.savePlaybackResumeState(any()))
          .thenAnswer((_) async {});
      when(() => h.cache.savePlayHistory(any())).thenAnswer((_) async {});
      when(() => h.cache.getCachedAudio(any())).thenAnswer((_) async => null);
      when(() => h.client.reportPlaybackStart(
          track: any(named: 'track'),
          position: any(named: 'position'),
          isPaused: any(named: 'isPaused'),
          playSessionId: any(named: 'playSessionId'),
          duration: any(named: 'duration'))).thenAnswer((_) async {});
      when(() => cast.isConnected).thenReturn(!connecting);
      var localAudible = connecting;
      when(h.playback.pause).thenAnswer((_) async => localAudible = false);
      Future<void> localSetQueue() => h.playback.setQueue(any(),
          startIndex: any(named: 'startIndex'),
          cacheStore: any(named: 'cacheStore'),
          headers: any(named: 'headers'));
      when(localSetQueue).thenAnswer((_) async {
        when(() => cast.isConnected).thenReturn(true);
      });
      when(cast.pause).thenAnswer((_) async {});
      final loaded = <String>[];
      when(() => cast.cast(any(),
          streamUrl: any(named: 'streamUrl'),
          httpHeaders: any(named: 'httpHeaders'),
          startPosition: Duration.zero,
          autoPlay: true)).thenAnswer((call) async {
        loaded.add((call.positionalArguments.single as MediaItem).id);
        expect(localAudible, isFalse);
        if (rejected) throw StateError('receiver rejected LOAD');
      });
      final tracks = [_track('first'), _track('tapped')];
      await h.state.playFromList(tracks, tracks.last);
      expect(loaded, ['tapped']);
      expect(h.state.nowPlaying?.id, rejected ? old.id : 'tapped');
      expect(h.state.queue.map((t) => t.id),
          rejected ? [old.id] : ['first', 'tapped']);
      if (!rejected) {
        await h.state.togglePlayback();
        verify(cast.pause).called(1);
      }
      if (connecting) {
        verify(localSetQueue).called(1);
        verify(h.playback.pause).called(1);
      } else {
        verifyNever(localSetQueue);
      }
      verifyNever(h.playback.play);
    });
  }

  test('disposing during a Cast disconnect does not restart the player',
      () async {
    final cast = _MockChromecast();
    when(() => cast.isConnected).thenReturn(false);
    final h = await buildServerRaceState(chromecast: cast);
    final ending = Completer<void>();
    when(() => cast.disconnect()).thenAnswer((_) => ending.future);
    when(() => cast.remotePosition).thenReturn(const Duration(seconds: 27));
    when(() => cast.remotePlaying).thenReturn(true);
    final handoff = h.state.disconnectCasting();
    h.dispose();
    ending.complete();
    await handoff;
    verifyNever(() => h.playback.seek(any()));
    verifyNever(h.playback.play);
  });

  for (final pause in [false, true]) {
    test(
        pause
            ? 'a local pause cancels a pending autoplay LOAD'
            : 'a second picker attempt cannot take over an in-flight LOAD',
        () async {
      final cast = _MockChromecast();
      when(() => cast.isConnected).thenReturn(false);
      final h = await buildServerRaceState(chromecast: cast);
      final queue = [_track('first'), _track('current')];
      when(() => h.cache.loadPlaybackResumeState()).thenAnswer((_) async =>
          PlaybackResumeState(
              track: queue[1],
              queue: queue,
              currentIndex: 1,
              position: const Duration(seconds: 2)));
      await h.state.switchServer('server-2', addressId: 'address-2');
      const receiver = ChromecastReceiver(id: 'one', name: 'speaker');
      const other = ChromecastReceiver(id: 'two', name: 'other speaker');
      when(() => h.cache.getCachedAudio(any())).thenAnswer((_) async => null);
      when(() => cast.connect(receiver)).thenAnswer((_) async {});
      final started = Completer<void>();
      final finish = Completer<void>();
      when(() => cast.cast(any(),
          streamUrl: any(named: 'streamUrl'),
          httpHeaders: any(named: 'httpHeaders'),
          startPosition: any(named: 'startPosition'),
          autoPlay: any(named: 'autoPlay'))).thenAnswer((_) {
        started.complete();
        return finish.future;
      });
      when(() => cast.disconnect()).thenAnswer((_) async {});
      when(() => h.playback.isPlaying).thenReturn(true);
      final attempt = h.state.connectAndCast(receiver);
      await started.future;
      await h.state.connectAndCast(other);
      verifyNever(() => cast.connect(other));
      if (pause) {
        when(() => h.playback.pause()).thenAnswer((_) async {
          when(() => h.playback.isPlaying).thenReturn(false);
        });
        await h.state.togglePlayback();
        finish.complete();
        await expectLater(attempt, throwsStateError);
        verify(cast.disconnect).called(1);
        verifyNever(h.playback.play);
        return;
      }
      // A server switch changes the local playback selection before LOAD returns.
      when(() => h.cache.savePlaybackResumeState(any()))
          .thenAnswer((_) async {});
      when(() => h.client.reportPlaybackStopped(
          track: any(named: 'track'),
          position: any(named: 'position'),
          isPaused: any(named: 'isPaused'),
          completed: any(named: 'completed'),
          playSessionId: any(named: 'playSessionId'),
          duration: any(named: 'duration'))).thenAnswer((_) async {});
      when(() => h.servers.activate('server-1', addressId: 'address-1'))
          .thenAnswer((_) async => StoredServerSession(
              server: _savedServer,
              session: AuthSession(
                  serverUrl: _savedServer.activeAddress.url,
                  userId: _savedServer.userId,
                  userName: _savedServer.userName,
                  accessToken: 'local-test')));
      when(() => h.cache.loadPlaybackResumeState())
          .thenAnswer((_) async => null);
      await h.state.switchServer('server-1', addressId: 'address-1');
      clearInteractions(h.playback);
      finish.complete();
      await expectLater(attempt, throwsStateError);
      verifyNever(h.playback.pause);
      verify(cast.disconnect).called(1);
    });
  }

  for (final playing in [true, false]) {
    test('Cast disconnect restores the track and position (playing=$playing)',
        () async {
      final cast = _MockChromecast();
      when(() => cast.isConnected).thenReturn(false);
      final h = await buildServerRaceState(chromecast: cast);
      final queue = [_track('first'), _track('current')];
      when(() => h.cache.loadPlaybackResumeState()).thenAnswer((_) async =>
          PlaybackResumeState(
              track: queue[1],
              queue: queue,
              currentIndex: 1,
              position: const Duration(seconds: 2)));
      await h.state.switchServer('server-2', addressId: 'address-2');
      const position = Duration(seconds: 27);
      when(() => cast.isConnected).thenReturn(true);
      when(() => cast.remotePosition).thenReturn(position);
      when(() => cast.remotePlaying).thenReturn(playing);
      when(() => cast.disconnect()).thenAnswer((_) async {
        when(() => cast.isConnected).thenReturn(false);
        when(() => cast.remotePosition).thenReturn(Duration.zero);
        when(() => cast.remotePlaying).thenReturn(false);
      });
      when(() => h.playback.setQueue(any(),
          startIndex: 1,
          startPosition: position,
          cacheStore: h.cache,
          headers: any(named: 'headers'))).thenAnswer((_) async {});
      final songEnded = Completer<void>();
      when(() => h.playback.play()).thenAnswer((_) => songEnded.future);
      try {
        await h.state.disconnectCasting().timeout(const Duration(seconds: 2));
        expect(h.state.position, position);
        verify(() => h.playback.setQueue(any(),
            startIndex: 1,
            startPosition: position,
            cacheStore: h.cache,
            headers: any(named: 'headers'))).called(1);
        if (playing) {
          verify(() => h.playback.play()).called(1);
        } else {
          verifyNever(() => h.playback.play());
        }
      } finally {
        songEnded.complete();
      }
    });
  }
  test('editing a paused queue saves its next song and current index',
      () async {
    final h = await buildServerRaceState();
    when(() => h.cache.savePlaybackResumeState(any())).thenAnswer((_) async {});
    final repeated = _track('repeat');
    when(() => h.cache.loadPlaybackResumeState()).thenAnswer((_) async =>
        PlaybackResumeState(
            track: repeated,
            queue: [repeated, _track('middle'), repeated],
            currentIndex: 2,
            position: const Duration(seconds: 42)));
    await h.state.switchServer('server-2', addressId: 'address-2');
    when(() => h.playback.currentIndex).thenReturn(2);
    when(() => h.playback.appendToQueue(any(),
        cacheStore: any(named: 'cacheStore'),
        headers: any(named: 'headers'))).thenAnswer((_) async {});
    clearInteractions(h.cache);
    await h.state.enqueueTrack(_track('next'));
    final saved = verify(() => h.cache.savePlaybackResumeState(captureAny()))
        .captured
        .last as PlaybackResumeState;
    expect(saved.queue.map((item) => item.id),
        ['repeat', 'middle', 'repeat', 'next']);
    expect(saved.currentIndex, 2);
    expect(saved.position, const Duration(seconds: 42));
  });

  test('address switching must rebuild the restored playback URL', () async {
    final h = await buildServerRaceState();
    final alias = _savedServer.copyWith(addresses: [
      ..._savedServer.addresses,
      const ServerAddress(
          id: 'alias', name: 'Remote alias', url: 'https://alias.example.com'),
    ], activeAddressId: 'alias');
    const aliasSession = AuthSession(
        accessToken: 'token',
        serverUrl: 'https://alias.example.com',
        userId: 'user',
        userName: 'User');
    when(() => h.servers.activate('server-1', addressId: 'alias')).thenAnswer(
        (_) async => StoredServerSession(server: alias, session: aliasSession));
    final oldTrack = MediaItem(
        id: 'resume',
        title: 'Resume',
        album: 'Album',
        artists: const [],
        duration: const Duration(minutes: 3),
        imageUrl: null,
        streamUrl: h.runtime.buildStreamUrl(itemId: 'resume', userId: 'user'));
    when(() => h.cache.loadPlaybackResumeState()).thenAnswer((_) async =>
        PlaybackResumeState(
            track: oldTrack, position: const Duration(seconds: 15)));
    List<MediaItem>? restored;
    when(() => h.playback.setQueue(any(),
        startIndex: any(named: 'startIndex'),
        startPosition: any(named: 'startPosition'),
        cacheStore: any(named: 'cacheStore'),
        headers: any(named: 'headers'))).thenAnswer((call) async {
      restored = call.positionalArguments.single as List<MediaItem>;
    });
    expect(await h.state.switchServer('server-1', addressId: 'alias'), isTrue);
    expect(Uri.parse(restored!.single.streamUrl).host, 'alias.example.com');
  });
  test(
      'an old browse completes its own waiters without finishing the new browse',
      () async {
    final h = await buildServerRaceState();
    final oldResponse = Completer<List<MediaItem>>();
    final newResponse = Completer<List<MediaItem>>();
    var calls = 0;
    when(() => h.client.fetchLibraryTracks(
            startIndex: any(named: 'startIndex'), limit: any(named: 'limit')))
        .thenAnswer(
            (_) => calls++ == 0 ? oldResponse.future : newResponse.future);
    final oldLoad = h.state.loadLibraryTracks();
    final oldWaiter = h.state.loadLibraryTracks();
    await h.state.switchServer('server-2', addressId: 'address-2');
    final newLoad = h.state.loadLibraryTracks();
    var newWaiterFinished = false;
    final newWaiter =
        h.state.loadLibraryTracks().then((_) => newWaiterFinished = true);
    oldResponse.complete([_track('old')]);
    await Future.wait([oldLoad, oldWaiter]);
    expect(h.state.isLoadingTracks, isTrue);
    expect(newWaiterFinished, isFalse);
    expect(h.state.libraryTracks, isEmpty);
    newResponse.complete([_track('new')]);
    await Future.wait([newLoad, newWaiter]);
    expect(h.state.libraryTracks.map((t) => t.id), ['new']);
    expect(h.state.isLoadingTracks, isFalse);
  });

  test(
      'cache restoration finishing after another switch cannot replace its library',
      () async {
    final h = await buildServerRaceState();
    final oldSession = h.state.session!;
    final started = Completer<void>();
    final cached = Completer<List<Playlist>>();
    when(() => h.cache.loadPlaylists()).thenAnswer((_) {
      if (!started.isCompleted) {
        started.complete();
        return cached.future;
      }
      return Future.value([]);
    });
    when(() => h.servers.activate('server-1', addressId: 'address-1'))
        .thenAnswer((_) async =>
            StoredServerSession(server: _savedServer, session: oldSession));
    final pending = h.state.switchServer('server-2', addressId: 'address-2');
    await started.future;
    await h.state.switchServer('server-1', addressId: 'address-1');
    cached.complete([
      const Playlist(id: 'old', name: 'Old', trackCount: 1, imageUrl: null)
    ]);
    await pending;
    expect(h.state.activeServer!.id, 'server-1');
    expect(h.state.playlists, isEmpty);
  });

  test('identical playlist IDs on different servers do not accept stale tracks',
      () async {
    final h = await buildServerRaceState();
    const playlist =
        Playlist(id: 'shared', name: 'Shared', trackCount: 1, imageUrl: null);
    final started = Completer<void>();
    final oldResponse = Completer<List<MediaItem>>();
    when(() => h.cache.loadPlaylistTracks('shared'))
        .thenAnswer((_) async => []);
    when(() => h.client.fetchPlaylistTracks('shared')).thenAnswer((_) {
      if (!started.isCompleted) {
        started.complete();
        return oldResponse.future;
      }
      return Future.value([_track('new')]);
    });
    final pending = h.state.selectPlaylist(playlist);
    await started.future;
    await h.state.switchServer('server-2', addressId: 'address-2');
    await h.state.selectPlaylist(playlist);
    oldResponse.complete([_track('old')]);
    await pending;
    expect(h.state.playlistTracks.map((t) => t.id), ['new']);
    verifyNever(() => h.cache.savePlaylistTracks(
        'shared',
        any(
            that: predicate<List<MediaItem>>(
                (tracks) => tracks.any((t) => t.id == 'old')))));
  });

  test('offline album loading cannot pin or cache old tracks on the new server',
      () async {
    final h = await buildServerRaceState();
    final started = Completer<void>();
    final response = Completer<List<MediaItem>>();
    when(() => h.cache.loadAlbumTracks('album')).thenAnswer((_) async => []);
    when(() => h.client.fetchAlbumTracks('album')).thenAnswer((_) {
      started.complete();
      return response.future;
    });
    when(() => h.cache.saveAlbumTracks(any(), any())).thenAnswer((_) async {});
    final pending = h.state.makeAlbumAvailableOffline(_album('album'));
    await started.future;
    await h.state.switchServer('server-2', addressId: 'address-2');
    response.complete([_track('old')]);
    await pending;
    expect(h.state.downloadQueue, isEmpty);
    verifyNever(() => h.cache.setPinnedAudioItem(any(), true));
    verifyNever(() => h.cache.saveAlbumTracks(any(), any()));
  });

  test('playback cache preparation cannot set a queue after switching servers',
      () async {
    final h = await buildServerRaceState();
    final started = Completer<void>();
    final lookup = Completer<bool>();
    when(() => h.cache.isAudioCached(any())).thenAnswer((_) {
      started.complete();
      return lookup.future;
    });
    final track = _track('old');
    final pending = h.state.playFromList([track], track);
    await started.future;
    await h.state.switchServer('server-2', addressId: 'address-2');
    lookup.complete(false);
    await pending;
    expect(h.state.queue, isEmpty);
    expect(h.state.nowPlaying, isNull);
    verifyNever(() => h.playback.setQueue(any(),
        startIndex: any(named: 'startIndex'),
        cacheStore: any(named: 'cacheStore'),
        headers: any(named: 'headers')));
  });

  test('work started during a switch is invalidated when its session changes',
      () async {
    final h = await buildServerRaceState();
    final activated = Completer<StoredServerSession?>();
    when(() => h.servers.activate('server-2', addressId: 'address-2'))
        .thenAnswer((_) => activated.future);
    final switching = h.state.switchServer('server-2', addressId: 'address-2');
    final response = Completer<List<MediaItem>>();
    when(() => h.client.fetchLibraryTracks(
        startIndex: any(named: 'startIndex'),
        limit: any(named: 'limit'))).thenAnswer((_) => response.future);
    final loading = h.state.loadLibraryTracks();
    activated.complete(const StoredServerSession(
        server: _remoteSavedServer,
        session: AuthSession(
            accessToken: 'remote-token',
            serverUrl: 'https://remote.example.com',
            userId: 'remote-user',
            userName: 'Remote User')));
    await switching;
    response.complete([_track('old')]);
    await loading;
    expect(h.state.libraryTracks, isEmpty);
    verifyNever(() => h.cache.saveLibraryTracks(any()));
  });

  test('late library results stay out of offline mode', () async {
    final h = await buildServerRaceState();
    final playlists = Completer<List<Playlist>>();
    final albums = Completer<List<Album>>();
    final tracks = Completer<List<MediaItem>>();
    final fetchingAlbums = Completer<void>();
    when(() => h.client.fetchPlaylists()).thenAnswer((_) => playlists.future);
    when(() => h.client.fetchAlbums()).thenAnswer((_) {
      fetchingAlbums.complete();
      return albums.future;
    });
    when(() => h.client.fetchLibraryTracks(
        startIndex: 0,
        limit: any(named: 'limit'))).thenAnswer((_) => tracks.future);
    clearInteractions(h.cache);
    final pending = Future.wait([
      h.state.refreshLibrary(),
      h.state.loadAlbums(),
      h.state.loadLibraryTracks(reset: true),
    ]);
    await fetchingAlbums.future;
    await h.state.setOfflineMode(true);
    playlists.complete(const [
      Playlist(id: 'remote', name: 'Remote', trackCount: 1, imageUrl: null),
    ]);
    albums.complete([_album('remote')]);
    tracks.complete([_track('remote')]);
    await pending;
    expect(h.state.playlists, isEmpty);
    expect(h.state.albums, isEmpty);
    expect(h.state.libraryTracks, isEmpty);
    verifyNever(() => h.cache.savePlaylists(any()));
    verifyNever(() => h.cache.saveAlbums(any()));
    verifyNever(() => h.cache.saveLibraryTracks(any()));
  });

  test('tapping a missing track offline does not play a different song',
      () async {
    final h = await buildServerRaceState();
    final local = _track('local');
    final missing = _track('missing');
    when(() => h.playback.processingState).thenReturn(ProcessingState.idle);
    when(() => h.cache.loadPinnedAudio())
        .thenAnswer((_) async => {local.streamUrl});
    when(() => h.cache.loadCachedAudioEntries()).thenAnswer((_) async => [
          CachedAudioEntry(
            cacheKey: local.streamUrl,
            title: local.title,
            album: local.album,
            artists: local.artists,
            cachedAt: DateTime(2026),
            bytes: 1,
            mediaItem: local,
          ),
        ]);
    await h.state.refreshMediaCacheBytes();
    await h.state.setOfflineMode(true);
    expect(h.state.isTrackAvailableOffline(local), isTrue);
    await h.state.playFromList([local, missing], missing);
    verifyNever(() => h.playback.setQueue(any(),
        startIndex: any(named: 'startIndex'),
        cacheStore: any(named: 'cacheStore'),
        headers: any(named: 'headers')));
  });

  test('entering offline mode cannot replace a newer playback selection',
      () async {
    final cache = _MockCacheStore();
    final playback = _MockPlaybackController();
    final settings = _MockSettingsStore();
    final state = buildState(
        cacheStore: cache,
        client: _MockJellyfinClient(),
        playback: playback,
        serverStore: _MockServerStore(),
        settingsStore: settings);
    addTearDown(state.dispose);
    when(() => settings.saveOfflineMode(any())).thenAnswer((_) async {});
    when(() => playback.processingState).thenReturn(ProcessingState.idle);
    when(() => cache.savePlayHistory(any())).thenAnswer((_) async {});
    when(() => cache.savePlaybackResumeState(any())).thenAnswer((_) async {});
    when(() => playback.setQueue(any(),
        startIndex: any(named: 'startIndex'),
        startPosition: any(named: 'startPosition'),
        cacheStore: any(named: 'cacheStore'),
        headers: any(named: 'headers'))).thenAnswer((_) async {});
    when(() => playback.play()).thenAnswer((_) async {});
    final oldTrack = _track('old-selection');
    final newTrack = _track('new-selection');
    when(() => cache.loadPinnedAudio())
        .thenAnswer((_) async => {newTrack.streamUrl});
    when(() => cache.loadCachedAudioEntries()).thenAnswer((_) async => [
          CachedAudioEntry(
              cacheKey: newTrack.streamUrl,
              title: newTrack.title,
              album: newTrack.album,
              artists: newTrack.artists,
              cachedAt: DateTime(2026),
              bytes: 1,
              mediaItem: newTrack),
        ]);
    await state.makeTrackAvailableOffline(newTrack);
    await state.playFromList([oldTrack], oldTrack);
    final clearing = Completer<void>();
    final cleared = Completer<void>();
    when(() => playback.clearQueue(keepCurrent: false)).thenAnswer((_) {
      clearing.complete();
      return cleared.future;
    });
    final transition = state.setOfflineMode(true);
    await clearing.future;
    await state.playFromList([newTrack], newTrack);
    cleared.complete();
    await transition;
    expect(state.queue.single.id, newTrack.id);
    expect(state.nowPlaying?.id, newTrack.id);
  });
  test(
      'resuming pins cannot enqueue a track after its cache lookup crosses a switch',
      () async {
    final h = await buildServerRaceState();
    final original = h.state.session!;
    final track = _track('resume-pin');
    final key =
        h.runtime.buildStreamUrl(itemId: track.id, userId: original.userId);
    when(() => h.servers.activate('server-1', addressId: 'address-1'))
        .thenAnswer((_) async =>
            StoredServerSession(server: _savedServer, session: original));
    when(() => h.cache.loadPinnedAudio()).thenAnswer((_) async => {key});
    when(() => h.cache.loadPinnedAudioItems()).thenAnswer((_) async => [track]);
    final started = Completer<void>();
    final lookup = Completer<bool>();
    when(() => h.cache.isAudioCached(any())).thenAnswer((_) {
      if (!started.isCompleted) started.complete();
      return lookup.future;
    });
    await h.state.setDownloadsPaused(true);
    await h.state.switchServer('server-1', addressId: 'address-1');
    await started.future;
    when(() => h.cache.loadPinnedAudio()).thenAnswer((_) async => {});
    when(() => h.cache.loadPinnedAudioItems()).thenAnswer((_) async => []);
    await h.state.switchServer('server-2', addressId: 'address-2');
    lookup.complete(false);
    await Future<void>.delayed(Duration.zero);
    expect(h.state.downloadQueue, isEmpty);
  });

  test('a late sign-in response restores the newer active client session',
      () async {
    final h = await buildServerRaceState();
    final response = Completer<AuthSession>();
    final oldSession = h.state.session!;
    when(() => h.client.authenticate(
        serverUrl: 'https://example.com',
        username: 'user',
        password: 'password')).thenAnswer((_) async {
      final session = await response.future;
      h.runtime.updateSession(
          session); // Real authenticate updates the client eagerly.
      return session;
    });
    final pending = h.state.signIn(
        serverUrl: 'https://example.com',
        username: 'user',
        password: 'password');
    await h.state.switchServer('server-2', addressId: 'address-2');
    response.complete(oldSession);
    expect(await pending, isFalse);
    expect(h.state.activeServer!.id, 'server-2');
    expect(h.runtime.authorizationHeaders!['Authorization'],
        contains('remote-token'));
    // Only the harness's original sign-in was stored.
    verify(() =>
            h.servers.addAuthenticatedServer(any(), name: any(named: 'name')))
        .called(1);
  });

  test('an old favorite failure cannot roll back the new profile', () async {
    final h = await buildServerRaceState();
    final response = Completer<void>();
    when(() => h.client.setFavorite(itemId: 'old', isFavorite: true))
        .thenAnswer((_) => response.future);
    final pending = h.state.setTrackFavorite(_track('old'), true);
    await h.state.switchServer('server-2', addressId: 'address-2');
    clearInteractions(h.cache);
    response.completeError(StateError('old server failed'));
    await pending;
    expect(h.state.favoriteTracks, isEmpty);
    verifyNever(() => h.cache.saveFavoriteTracks(any()));
  });

  test(
      'a playlist delete does not reach the new server after a cache-write delay',
      () async {
    final h = await buildServerRaceState();
    final saved = Completer<void>();
    when(() => h.cache.savePlaylists(any())).thenAnswer((_) => saved.future);
    const playlist =
        Playlist(id: 'shared', name: 'Shared', trackCount: 0, imageUrl: null);
    final pending = h.state.deletePlaylist(playlist);
    // The new server's refresh must not wait on the old cache write.
    when(() => h.cache.savePlaylists(any())).thenAnswer((_) async {});
    await h.state.switchServer('server-2', addressId: 'address-2');
    saved.complete();
    await pending;
    verifyNever(() => h.client.deletePlaylist(any()));
  });
  test('whole-library removal cannot change the new profile after a switch',
      () async {
    final h = await buildServerRaceState();
    final release = Completer<Set<String>>();
    when(() => h.cache.removeWholeLibrarySelection())
        .thenAnswer((_) => release.future);
    final pending = h.state.removeWholeLibraryOfflineSelection();
    await h.state.switchServer('server-2', addressId: 'address-2');
    final pins = h.state.pinnedAudio.toSet();
    release.complete({'server-1:audio:old'});
    expect((await pending).removedTrackCount, 0);
    expect(h.state.pinnedAudio, pins);
  });

  test(
      'cache cancellation keeps pinned intent queued instead of leaving it active',
      () async {
    final h = await buildServerRaceState();
    when(() => h.cache.isAudioCached(any())).thenAnswer((_) async => false);
    final stream = StreamController<FileResponse>();
    when(() => h.cache.downloadAudioWithProgress(any(),
        headers: any(named: 'headers'),
        requiresWifi: any(named: 'requiresWifi'),
        userInitiated: any(named: 'userInitiated'),
        requirePin: any(named: 'requirePin'))).thenAnswer((_) => stream.stream);
    await h.state.makeTrackAvailableOffline(_track('cleared'));
    await Future<void>.delayed(Duration.zero);
    expect(h.state.downloadQueue.single.status, DownloadStatus.downloading);
    await h.state.setDownloadsPaused(true);
    stream.addError(const CacheDownloadCancelled());
    await stream.close();
    await Future<void>.delayed(Duration.zero);
    expect(h.state.downloadQueue.single.status, DownloadStatus.queued);
  });
  test(
      'temporary failures back off without blocking other songs, then retry automatically',
      () async {
    final h = await buildServerRaceState();
    when(() => h.cache.isAudioCached(any())).thenAnswer((_) async => false);
    final attempted = <String>[];
    when(() => h.cache.downloadAudioWithProgress(any(),
        headers: any(named: 'headers'),
        requiresWifi: any(named: 'requiresWifi'),
        userInitiated: any(named: 'userInitiated'),
        requirePin: any(named: 'requirePin'))).thenAnswer((call) async* {
      final track = call.positionalArguments.first as MediaItem;
      attempted.add(track.id);
      if (track.id == 'retry' &&
          attempted.where((id) => id == 'retry').length == 1) {
        throw const AudioDownloadFailure('temporary',
            retryable: true, retryAfter: Duration(milliseconds: 30));
      }
      yield FileInfo(const LocalFileSystem().file('/tmp/completed'),
          FileSource.Online, DateTime(2100), track.streamUrl);
    });
    await h.state
        .makeWholeLibraryAvailableOffline([_track('retry'), _track('other')]);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(attempted, ['retry', 'other', 'retry']);
    expect(h.state.downloadQueue, isEmpty);
  });

  test('authentication failures pause the queue and request sign-in', () async {
    final h = await buildServerRaceState();
    when(() => h.cache.isAudioCached(any())).thenAnswer((_) async => false);
    var attempts = 0;
    when(() => h.cache.downloadAudioWithProgress(any(),
        headers: any(named: 'headers'),
        requiresWifi: any(named: 'requiresWifi'),
        userInitiated: any(named: 'userInitiated'),
        requirePin: any(named: 'requirePin'))).thenAnswer((_) async* {
      attempts++;
      throw const AudioDownloadFailure('Sign in again to download this song.',
          requiresSignIn: true);
    });
    await h.state.makeTrackAvailableOffline(_track('unauthorized'));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(attempts, 1);
    expect(
        h.state.downloadQueue.single.status, DownloadStatus.waitingForSignIn);
    expect(h.state.needsSignIn, isTrue);
    expect(
        h.state.downloadQueue.single.errorMessage, contains('Sign in again'));
    await h.state.makeTrackAvailableOffline(_track('wait-for-login'));
    await Future<void>.delayed(Duration.zero);
    expect(attempts, 1);
  });

  test('an old server authentication error cannot block the new server',
      () async {
    final h = await buildServerRaceState();
    final report =
        verify(() => h.client.onAuthenticationRequired = captureAny())
            .captured
            .single as void Function(AuthSession);
    final old = h.state.session!;
    await h.state.switchServer('server-2', addressId: 'address-2');
    report(old);
    expect(h.state.needsSignIn, isFalse);
    report(h.state.session!);
    expect(h.state.needsSignIn, isTrue);
    expect(h.state.activeServer!.id, 'server-2');
  });

  testWidgets(
      'a library 401 offers sign-in without a callback and resumes downloads',
      (tester) async {
    await tester.runAsync(() async {
      await LogService.instance;
    });
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final h = await buildServerRaceState(
        httpClient:
            http_testing.MockClient((_) async => http.Response('', 401)));
    final old = h.state.session!;
    final key = h.runtime.buildStreamUrl(itemId: 'blocked', userId: old.userId);
    final pending = DownloadTask(
        track: _track('blocked'),
        status: DownloadStatus.waitingForSignIn,
        queuedAt: DateTime(2026));
    when(() => h.cache.loadDownloadQueue()).thenAnswer((_) async => [pending]);
    when(() => h.cache.loadPinnedAudio()).thenAnswer((_) async => {key});
    when(() => h.cache.isAudioCached(any())).thenAnswer((_) async => false);
    when(() => h.client.authenticate(
            serverUrl: old.serverUrl,
            username: _savedServer.userName,
            password: 'wrong'))
        .thenThrow(JellyfinRequestException('Incorrect password.'));
    const renewed = AuthSession(
        accessToken: 'new-token',
        serverUrl: 'https://example.com',
        userId: 'user',
        userName: 'User');
    when(() => h.client.authenticate(
        serverUrl: old.serverUrl,
        username: _savedServer.userName,
        password: 'correct')).thenAnswer((_) async => renewed);
    when(() =>
            h.servers.addAuthenticatedServer(renewed, name: any(named: 'name')))
        .thenAnswer((_) async =>
            const StoredServerSession(server: _savedServer, session: renewed));
    // Exercise the real HTTP error path even without a registered callback,
    // as can happen when an existing AppState survives hot reload.
    when(() => h.client.fetchPlaylists())
        .thenAnswer((_) => h.runtime.fetchPlaylists());
    await h.state.refreshLibrary();
    expect(h.state.needsSignIn, isTrue);
    await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: h.state,
      child: const MaterialApp(
          home: Scaffold(
              body: Column(children: [
        ServerErrorBanner(),
        Text('Cached library'),
      ]))),
    ));
    final message = find.text('Sign in again to Example.');
    final action = find.widgetWithText(TextButton, 'Sign in again');
    expect(message, findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(tester.getSize(find.byType(MaterialBanner)).height,
        lessThanOrEqualTo(56));
    expect(
        tester.getCenter(action).dy, closeTo(tester.getCenter(message).dy, 1));
    tester.view.physicalSize = const Size(320, 800);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(tester.getRect(action).right, lessThanOrEqualTo(320));
    expect(find.text('Cached library'), findsOneWidget);
    await tester.tap(find.text('Sign in again'));
    await tester.pumpAndSettle();
    expect(find.text(old.serverUrl), findsOneWidget);
    expect(find.text(_savedServer.userName), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'wrong');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Incorrect password.'), findsOneWidget);
    expect(h.state.session, same(old));
    expect(h.state.needsSignIn, isTrue);
    when(() => h.client.fetchPlaylists()).thenAnswer((_) async => []);
    await tester.enterText(find.byType(TextField), 'correct');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(MaterialBanner), findsNothing);
    expect(h.state.activeServer!.id, _savedServer.id);
    expect(h.state.pinnedAudio, {key});
    expect(h.state.session, same(renewed));
    verify(() => h.cache.downloadAudioWithProgress(any(),
        headers: any(named: 'headers'),
        requiresWifi: any(named: 'requiresWifi'),
        userInitiated: any(named: 'userInitiated'),
        requirePin: true)).called(1);
    verifyNever(() => h.cache.clearScope(any()));
    await tester.pumpWidget(const SizedBox.shrink());
    h.dispose();
  });

  testWidgets('a home refresh error stays visible until Retry succeeds',
      (tester) async {
    await tester.runAsync(() async {
      await LogService.instance;
    });
    final h = await buildServerRaceState();
    when(() => h.client.fetchPlaylists())
        .thenThrow(StateError('Server unavailable'));
    await h.state.refreshLibrary();
    await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: h.state,
      child: const MaterialApp(home: Scaffold(body: ServerErrorBanner())),
    ));
    expect(find.text('Could not refresh Example.'), findsOneWidget);
    expect(find.byTooltip(h.state.libraryError!), findsOneWidget);
    expect(find.text('Sign in again'), findsNothing);
    when(() => h.client.fetchPlaylists()).thenAnswer((_) async => []);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(MaterialBanner), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    h.dispose();
  });

  test('reauthentication cannot replace the saved account with another user',
      () async {
    final h = await buildServerRaceState();
    final original = h.state.session;
    when(() => h.client.authenticate(
            serverUrl: 'https://example.com',
            username: _savedServer.userName,
            password: 'password'))
        .thenAnswer((_) async => const AuthSession(
            accessToken: 'other-token',
            serverUrl: 'https://example.com',
            userId: 'other-user',
            userName: 'User'));
    clearInteractions(h.servers);
    expect(
        await h.state.reauthenticateServer(_savedServer, password: 'password'),
        isFalse);
    expect(h.state.session, same(original));
    expect(h.state.authError, contains('saved account'));
    verifyNever(() =>
        h.servers.addAuthenticatedServer(any(), name: any(named: 'name')));
  });

  test('restored pending downloads start even when no new pins are discovered',
      () async {
    final h = await buildServerRaceState();
    final track = _track('restored');
    final session = h.state.session!;
    final key =
        h.runtime.buildStreamUrl(itemId: track.id, userId: session.userId);
    when(() => h.servers.activate('server-1', addressId: 'address-1'))
        .thenAnswer((_) async =>
            StoredServerSession(server: _savedServer, session: session));
    when(() => h.cache.loadPinnedAudio()).thenAnswer((_) async => {key});
    when(() => h.cache.loadPinnedAudioItems()).thenAnswer((_) async => [track]);
    when(() => h.cache.isAudioCached(any())).thenAnswer((_) async => false);
    when(() => h.cache.loadDownloadQueue()).thenAnswer((_) async => [
          DownloadTask(
              track: track,
              status: DownloadStatus.queued,
              queuedAt: DateTime(2026)),
        ]);
    await h.state.switchServer('server-1', addressId: 'address-1');
    await Future<void>.delayed(Duration.zero);
    verify(() => h.cache.downloadAudioWithProgress(any(),
        headers: any(named: 'headers'),
        requiresWifi: any(named: 'requiresWifi'),
        userInitiated: any(named: 'userInitiated'),
        requirePin: true)).called(1);
  });

  test('automatic favorites refresh does not retry a stopped download',
      () async {
    final h = await buildServerRaceState();
    when(() => h.cache.isAudioCached(any())).thenAnswer((_) async => false);
    var attempts = 0;
    when(() => h.cache.downloadAudioWithProgress(any(),
        headers: any(named: 'headers'),
        requiresWifi: any(named: 'requiresWifi'),
        userInitiated: any(named: 'userInitiated'),
        requirePin: any(named: 'requirePin'))).thenAnswer((_) async* {
      attempts++;
      throw const AudioDownloadStopped();
    });
    final track = _track('stopped');
    await h.state.makeTrackAvailableOffline(track, userInitiated: false);
    await Future<void>.delayed(Duration.zero);
    expect(h.state.downloadQueue.single.status, DownloadStatus.stopped);
    await h.state.makeTrackAvailableOffline(track, userInitiated: false);
    await Future<void>.delayed(Duration.zero);
    expect(attempts, 1);
    expect(h.state.downloadQueue.single.status, DownloadStatus.stopped);
  });

  test('retrying while paused persists the new queue intent', () async {
    final h = await buildServerRaceState();
    when(() => h.cache.isAudioCached(any())).thenAnswer((_) async => false);
    when(() => h.cache.downloadAudioWithProgress(any(),
        headers: any(named: 'headers'),
        requiresWifi: any(named: 'requiresWifi'),
        userInitiated: any(named: 'userInitiated'),
        requirePin: any(named: 'requirePin'))).thenAnswer((_) async* {
      throw const AudioDownloadStopped();
    });
    await h.state.makeTrackAvailableOffline(_track('retry-paused'));
    await Future<void>.delayed(const Duration(milliseconds: 150));
    await h.state.setDownloadsPaused(true);
    clearInteractions(h.cache);
    h.state.retryDownload(h.state.downloadQueue.single);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final saved =
        verify(() => h.cache.saveDownloadQueue(captureAny())).captured;
    expect((saved.last as List<DownloadTask>).single.status,
        DownloadStatus.queued);
  });

  test('completed songs update counters without rescanning an active batch',
      () async {
    final h = await buildServerRaceState();
    when(() => h.cache.isAudioCached(any())).thenAnswer((_) async => false);
    final first = StreamController<FileResponse>();
    final second = StreamController<FileResponse>();
    when(() => h.cache.downloadAudioWithProgress(any(),
            headers: any(named: 'headers'),
            requiresWifi: any(named: 'requiresWifi'),
            userInitiated: any(named: 'userInitiated'),
            requirePin: any(named: 'requirePin')))
        .thenAnswer((call) =>
            (call.positionalArguments.first as MediaItem).id == 'counted'
                ? first.stream
                : second.stream);
    await h.state.makeWholeLibraryAvailableOffline(
        [_track('counted'), _track('waiting')]);
    await Future<void>.delayed(Duration.zero);
    clearInteractions(h.cache);
    first.add(CachedAudioFile(
        FileInfo(const LocalFileSystem().file('/tmp/complete'),
            FileSource.Online, DateTime(2100), _track('counted').streamUrl),
        42));
    await first.close();
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(h.state.mediaCacheBytesListenable.value, 42);
    expect(h.state.pinnedCacheBytesListenable.value, 42);
    verifyNever(() => h.cache.loadCachedAudioEntries());
    await second.close();
  });
}
