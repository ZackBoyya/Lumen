import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models/track.dart';
import '../data/local/database.dart';
import 'audio_player_handler.dart';

final audioHandlerProvider = Provider<AudioPlayerHandler>((ref) {
  throw UnimplementedError('AudioPlayerHandler must be overridden at startup');
});

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final currentTrackProvider = StreamProvider<Track?>((ref) {
  return ref.watch(audioHandlerProvider).currentTrackStream;
});

final queueTracksProvider = StreamProvider<List<Track>>((ref) {
  return ref.watch(audioHandlerProvider).tracksStream;
});

final isPlayingProvider = StreamProvider<bool>((ref) {
  return ref
      .watch(audioHandlerProvider)
      .playbackState
      .map((state) => state.playing)
      .distinct();
});

final positionProvider = StreamProvider<Duration>((ref) {
  return ref.watch(audioHandlerProvider).positionStream;
});

final durationProvider = StreamProvider<Duration?>((ref) {
  return ref.watch(audioHandlerProvider).durationStream;
});

final telemetryProvider = StreamProvider<PlaybackTelemetry>((ref) {
  return ref.watch(audioHandlerProvider).telemetryStream;
});

final sleepTimerProvider = StreamProvider<Duration?>((ref) {
  return ref.watch(audioHandlerProvider).sleepRemainingStream;
});
