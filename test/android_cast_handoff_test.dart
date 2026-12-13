import 'dart:async';

import 'package:coppelia/services/android_cast_handoff.dart';
import 'package:flutter_chrome_cast/flutter_chrome_cast.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Sessions extends Mock
    implements GoogleCastSessionManagerPlatformInterface {}

class _Media extends Mock
    implements GoogleCastRemoteMediaClientPlatformInterface {}

class _Device extends Mock implements GoogleCastDevice {}

class _Session extends Mock implements GoogleCastSession {}

void main() {
  late _Sessions sessions;
  late _Media media;
  late AndroidCastHandoff handoff;
  late StreamController<GoogleCastSession?> sessionEvents;
  late StreamController<GoggleCastMediaStatus?> statuses;
  final track = GoogleCastMediaInformation(
      contentId: 'song:2',
      streamType: CastMediaStreamType.buffered,
      contentType: 'audio/mpeg');
  final previousLoad = GoogleCastMediaInformation(
      contentId: 'song:1',
      streamType: CastMediaStreamType.buffered,
      contentType: 'audio/mpeg');

  GoggleCastMediaStatus status(CastMediaPlayerState state,
          {GoogleCastMediaInformation? loaded,
          GoogleCastMediaIdleReason? reason}) =>
      GoggleCastMediaStatus(
          mediaSessionID: 1,
          idleReason: reason,
          playerState: state,
          playbackRate: 1,
          volume: 1,
          isMuted: false,
          repeatMode: GoogleCastMediaRepeatMode.off,
          mediaInformation: loaded ?? track);

  setUp(() {
    sessions = _Sessions();
    media = _Media();
    handoff = AndroidCastHandoff(sessions, media);
    final current = _Session();
    when(() => current.sessionID).thenReturn('cast-session');
    when(() => sessions.currentSession).thenReturn(current);
    when(() => sessions.connectionState)
        .thenReturn(GoogleCastConnectState.connected);
    sessionEvents = StreamController.broadcast(sync: true);
    statuses = StreamController.broadcast(sync: true);
    when(() => sessions.currentSessionStream)
        .thenAnswer((_) => sessionEvents.stream);
    when(() => media.mediaStatusStream).thenAnswer((_) => statuses.stream);
    addTearDown(sessionEvents.close);
    addTearDown(statuses.close);
  });

  test(
      'route selection does not finish the handoff until the chosen receiver connects',
      () async {
    final device = _Device();
    final session = _Session();
    when(() => sessions.currentSession).thenReturn(null);
    when(() => device.deviceID).thenReturn('speaker');
    when(() => session.device).thenReturn(device);
    when(() => sessions.startSessionWithDevice(device))
        .thenAnswer((_) async => true);
    var connected = false;
    final ready = handoff.connect(device).then((_) => connected = true);
    when(() => session.connectionState)
        .thenReturn(GoogleCastConnectState.connecting);
    sessionEvents.add(session);
    await Future<void>.delayed(Duration.zero);
    expect(connected, isFalse);
    when(() => session.connectionState)
        .thenReturn(GoogleCastConnectState.connected);
    sessionEvents.add(session);
    await ready;
    expect(sessionEvents.hasListener, isFalse);
  });

  for (final autoPlay in [false, true]) {
    test('receiver confirms loading a track with autoPlay=$autoPlay', () async {
      const start = Duration(seconds: 27);
      final stale = status(CastMediaPlayerState.playing, loaded: previousLoad);
      when(() => media.mediaStatus).thenReturn(stale);
      when(() =>
              media.loadMedia(track, playPosition: start, autoPlay: autoPlay))
          .thenAnswer((_) async {});
      var loaded = false;
      final loading =
          handoff.load(track, start, autoPlay).then((_) => loaded = true);
      statuses.add(stale);
      statuses.add(status(CastMediaPlayerState.playing, loaded: previousLoad));
      statuses.add(status(CastMediaPlayerState.buffering));
      statuses.add(status(autoPlay
          ? CastMediaPlayerState.paused
          : CastMediaPlayerState.playing));
      statuses.add(null);
      await Future<void>.delayed(Duration.zero);
      expect(loaded, isFalse);
      final active = status(autoPlay
          ? CastMediaPlayerState.playing
          : CastMediaPlayerState.paused);
      when(() => media.mediaStatus).thenReturn(active);
      statuses.add(active);
      await loading;
      expect(handoff.playing, autoPlay);
      expect(handoff.ownsPlayback, isTrue);
      const ticks = [
        Duration(seconds: 31),
        Duration(seconds: 4),
        Duration.zero
      ];
      when(() => media.playerPositionStream).thenAnswer(
          (_) => Stream.fromIterable([const Duration(seconds: 90), ...ticks]));
      expect(handoff.position, start);
      expect(await handoff.positions.toList(), ticks);
      expect(handoff.position, Duration.zero);
      expect(statuses.hasListener, isFalse);
    });
  }

  test('an error after buffering never transfers playback to the receiver',
      () async {
    when(() => media.loadMedia(track)).thenAnswer((_) async {});
    final failed =
        expectLater(handoff.load(track, Duration.zero, true), throwsStateError);
    statuses.add(status(CastMediaPlayerState.buffering));
    statuses.add(status(CastMediaPlayerState.idle,
        reason: GoogleCastMediaIdleReason.error));
    await failed;
    expect(handoff.ownsPlayback, isFalse);
    expect(statuses.hasListener, isFalse);
  });

  test('disconnect waits for the native session to end', () async {
    final session = _Session();
    when(() => sessions.currentSession).thenReturn(session);
    when(() => sessions.endSessionAndStopCasting())
        .thenAnswer((_) async => true);
    var ended = false;
    final ending = handoff.disconnect().then((_) => ended = true);
    when(() => session.connectionState)
        .thenReturn(GoogleCastConnectState.disconnecting);
    sessionEvents.add(session);
    await Future<void>.delayed(Duration.zero);
    expect(ended, isFalse);
    sessionEvents.add(null);
    await ending;
    expect(sessionEvents.hasListener, isFalse);
  });
}
