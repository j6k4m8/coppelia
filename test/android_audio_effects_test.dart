import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

import 'package:coppelia/services/android_audio_effects.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  late StreamController<PlayerEvent> events;
  late AndroidAudioEffects effects;
  late List<MethodCall> calls;
  late bool failNext;

  setUp(() {
    const channel = MethodChannel('coppelia/audio_effects');
    final messenger = binding.defaultBinaryMessenger;
    calls = [];
    failNext = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (failNext) {
        failNext = false;
        throw PlatformException(code: 'session_failed');
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    events = StreamController<PlayerEvent>.broadcast();
    addTearDown(events.close);
    effects = AndroidAudioEffects(events.stream);
  });

  void emit(int? id,
      {bool playing = true, ProcessingState state = ProcessingState.ready}) {
    events.add(PlayerEvent(
      playing: playing,
      playbackEvent: PlaybackEvent(
        androidAudioSessionId: id,
        processingState: state,
      ),
    ));
  }

  Future<void> expectSessions(List<int?> ids) async {
    await pumpEventQueue();
    expect(calls, [
      for (final id in ids) isMethodCall('setSession', arguments: id),
    ]);
    calls.clear();
  }

  test('Android audio effects follow the active local session', () async {
    emit(null);
    emit(0);
    emit(-1);
    emit(7, playing: false);
    await expectSessions([]);

    emit(7);
    emit(7);
    emit(7, state: ProcessingState.loading);
    emit(7, state: ProcessingState.buffering);
    emit(8);
    await expectSessions([7, 8]);

    emit(8, playing: false); // Cast handoff pauses local playback.
    emit(8, state: ProcessingState.buffering);
    await expectSessions([null, 8]);

    emit(null);
    emit(0);
    emit(8);
    await expectSessions([null, 8]);

    for (final state in [ProcessingState.idle, ProcessingState.completed]) {
      emit(8, state: state);
      emit(8);
      await expectSessions([null, 8]);
    }

    await effects.dispose();
    emit(9);
    await expectSessions([null]);
  });

  test('retries failed open on next event and close on dispose', () async {
    failNext = true;
    emit(7);
    await expectSessions([7]);
    emit(7);
    await expectSessions([7]);

    failNext = true;
    emit(7, playing: false);
    await expectSessions([null]);
    await effects.dispose();
    await expectSessions([null]);
  });

  test('reopens the original session after a failed replacement', () async {
    emit(7);
    await expectSessions([7]);

    failNext = true;
    emit(8);
    emit(7);
    await expectSessions([8, 7]);
    await effects.dispose();
  });
}
