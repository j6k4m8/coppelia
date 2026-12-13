import 'dart:async';

import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import 'log_service.dart';

/// Lets Android EQ apps follow the local player's audio session.
class AndroidAudioEffects {
  AndroidAudioEffects(Stream<PlayerEvent> events) {
    _subscription = events.listen(_onPlayerEvent);
  }

  static const _channel = MethodChannel('coppelia/audio_effects');
  late final StreamSubscription<PlayerEvent> _subscription;
  Future<void> _pending = Future.value();
  int? _sessionId;
  bool _needsRetry = false;

  void _onPlayerEvent(PlayerEvent event) {
    final playback = event.playbackEvent;
    final id = playback.androidAudioSessionId;
    final active = event.playing &&
        playback.processingState != ProcessingState.idle &&
        playback.processingState != ProcessingState.completed;
    final next = active && id != null && id > 0 ? id : null;
    _pending = _pending.then((_) => _setSession(next));
  }

  Future<void> _setSession(int? id) async {
    if (!_needsRetry && _sessionId == id) return;
    try {
      await _channel.invokeMethod<void>('setSession', id);
      _sessionId = id;
      _needsRetry = false;
    } on Exception catch (error) {
      // A failed replacement may already have closed the old session.
      _needsRetry = true;
      final log = await LogService.instance;
      await log.warning('Could not update Android audio effects: $error');
    }
  }

  Future<void> dispose() async {
    await _subscription.cancel();
    await _pending;
    await _setSession(null);
  }
}
