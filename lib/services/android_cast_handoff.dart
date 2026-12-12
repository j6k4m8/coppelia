import 'dart:async';

import 'package:flutter_chrome_cast/flutter_chrome_cast.dart';

/// The Android plugin acknowledges commands when queued, before the receiver
/// has connected, loaded the track, or disconnected.
class AndroidCastHandoff {
  AndroidCastHandoff(this.sessions, this.media);

  final GoogleCastSessionManagerPlatformInterface sessions;
  final GoogleCastRemoteMediaClientPlatformInterface media;
  String? _ownerSession;
  int _generation = 0;
  Duration _position = Duration.zero;
  bool get ownsPlayback =>
      _ownerSession != null &&
      _ownerSession == sessions.currentSession?.sessionID &&
      sessions.connectionState == GoogleCastConnectState.connected;

  Future<void> connect(GoogleCastDevice device) async {
    bool connected(GoogleCastSession? s) =>
        s?.device?.deviceID == device.deviceID &&
        s?.connectionState == GoogleCastConnectState.connected;
    if (connected(sessions.currentSession)) return;
    await _waitFor(
      sessions.currentSessionStream.where(connected),
      () async {
        if (!await sessions.startSessionWithDevice(device)) {
          throw StateError('Could not connect to the Chromecast receiver.');
        }
      },
      'connect',
    );
  }

  Future<void> load(GoogleCastMediaInformation track, Duration position,
      bool autoPlay) async {
    final generation = ++_generation;
    final sessionID = sessions.currentSession?.sessionID;
    if (sessionID == null) throw StateError('Chromecast is not connected.');
    await _waitFor(
      media.mediaStatusStream.where((status) {
        if (status == null ||
            status.mediaInformation?.contentId != track.contentId) {
          return false;
        }
        if (status.idleReason == GoogleCastMediaIdleReason.error) {
          throw StateError('Chromecast LOAD_FAILED.');
        }
        return status.playerState ==
            (autoPlay
                ? CastMediaPlayerState.playing
                : CastMediaPlayerState.paused);
      }),
      () => media.loadMedia(track, playPosition: position, autoPlay: autoPlay),
      'loadMedia',
    );
    if (_generation != generation ||
        sessions.currentSession?.sessionID != sessionID) {
      throw StateError('Chromecast session ended during load.');
    }
    _ownerSession = sessionID;
    _position = position;
  }

  Future<void> disconnect() async {
    ++_generation;
    if (sessions.currentSession == null) return;
    await _waitFor(
      sessions.currentSessionStream.where((s) =>
          s == null ||
          s.connectionState == GoogleCastConnectState.disconnected),
      () async {
        if (!await sessions.endSessionAndStopCasting()) {
          throw StateError(
              'Could not disconnect from the Chromecast receiver.');
        }
      },
      'disconnect',
    );
    _ownerSession = null;
  }

  Duration get position => _position;
  // The Android plugin replays an untagged position from its previous LOAD.
  // Until the next receiver tick, the requested start is the best snapshot.
  Stream<Duration> get positions => media.playerPositionStream
      .skip(1)
      .where((_) => ownsPlayback)
      .map((value) => _position = value);
  Stream<Duration> get durations => media.mediaStatusStream
      .where((_) => ownsPlayback)
      .map((status) => status?.mediaInformation?.duration ?? Duration.zero)
      .where((duration) => duration > Duration.zero)
      .distinct();
  bool get playing => _isPlaying(media.mediaStatus?.playerState);
  Stream<bool> get playingChanges => media.mediaStatusStream
      .where((status) => status != null && ownsPlayback)
      .map((status) => _isPlaying(status!.playerState))
      .distinct();

  static bool _isPlaying(CastMediaPlayerState? state) =>
      state == CastMediaPlayerState.playing ||
      state == CastMediaPlayerState.buffering;

  static Future<void> _waitFor<T>(Stream<T> confirmation,
      Future<void> Function() command, String name) async {
    final confirmed = Completer<void>();
    final subscription = confirmation.listen((_) {
      if (!confirmed.isCompleted) confirmed.complete();
    }, onError: (Object error, StackTrace stack) {
      if (!confirmed.isCompleted) confirmed.completeError(error, stack);
    });
    try {
      await Future.wait([confirmed.future, command()], eagerError: true)
          .timeout(const Duration(seconds: 20), onTimeout: () {
        throw TimeoutException('Chromecast $name timed out.');
      });
    } finally {
      await subscription.cancel();
    }
  }
}
