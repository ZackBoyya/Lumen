import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/core/models/track.dart';
import 'package:lumen/player/audio_player_handler.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const trackA = Track(
    id: 'track_a',
    title: 'Song A',
    artist: 'Artist A',
    audioUrl: 'http://127.0.0.1:40000/proxy/tok/stream/track_a',
  );
  const trackB = Track(
    id: 'track_b',
    title: 'Song B',
    artist: 'Artist B',
  );
  const trackC = Track(
    id: 'track_c',
    title: 'Song C',
    artist: 'Artist C',
  );

  test(
      'AudioPlayerHandler advances through queued tracks on completion and resolves lazily',
      () async {
    final loadedIds = <String>[];
    final startedHistory = <String>[];
    final resolvedCalls = <String>[];

    final handler = AudioPlayerHandler(
      attachAudioSession: false,
      onResolveStream: (track) async {
        resolvedCalls.add(track.id);
        return track.copyWith(
          audioUrl: 'http://127.0.0.1:40000/proxy/tok/stream/${track.id}',
        );
      },
      onTrackStarted: (track) => startedHistory.add(track.id),
      audioSourceLoader: (track, pos, autoPlay) async {
        expect(autoPlay, isTrue);
        loadedIds.add(track.id);
      },
    );
    addTearDown(handler.disposeHandler);

    await handler.setQueueAndPlay([trackA, trackB, trackC], initialIndex: 0);
    expect(handler.currentIndex, equals(0));
    expect(handler.currentTrack?.id, equals('track_a'));
    expect(loadedIds, equals(['track_a']));

    // Track A finishes -> must resolve and auto-play Track B.
    await handler.handleTrackCompletedForTest();
    expect(handler.currentIndex, equals(1));
    expect(handler.currentTrack?.id, equals('track_b'));
    expect(resolvedCalls, equals(['track_b']));
    expect(loadedIds, equals(['track_a', 'track_b']));
    expect(startedHistory, equals(['track_b']));

    // Track B finishes -> must resolve and auto-play Track C.
    await handler.handleTrackCompletedForTest();
    expect(handler.currentIndex, equals(2));
    expect(handler.currentTrack?.id, equals('track_c'));
    expect(loadedIds, equals(['track_a', 'track_b', 'track_c']));

    // Track C finishes with LoopMode.off -> stops at end of queue without looping.
    await handler.handleTrackCompletedForTest();
    expect(handler.currentIndex, equals(2));
    expect(loadedIds, equals(['track_a', 'track_b', 'track_c']));
  });

  test('AudioPlayerHandler skips unresolvable next track and plays subsequent track',
      () async {
    final loadedIds = <String>[];

    final handler = AudioPlayerHandler(
      attachAudioSession: false,
      onResolveStream: (track) async {
        if (track.id == 'track_b') return null;
        return track.copyWith(
          audioUrl: 'http://127.0.0.1:40000/proxy/tok/stream/${track.id}',
        );
      },
      audioSourceLoader: (track, pos, autoPlay) async {
        loadedIds.add(track.id);
      },
    );
    addTearDown(handler.disposeHandler);

    await handler.setQueueAndPlay([trackA, trackB, trackC], initialIndex: 0);
    await handler.handleTrackCompletedForTest();

    expect(handler.currentIndex, equals(2));
    expect(handler.currentTrack?.id, equals('track_c'));
    expect(loadedIds, equals(['track_a', 'track_c']));
  });

  test('AudioPlayerHandler supports LoopMode.all wrap-around and LoopMode.one repeat',
      () async {
    final loadedIds = <String>[];

    final handler = AudioPlayerHandler(
      attachAudioSession: false,
      onResolveStream: (track) async => track.copyWith(
        audioUrl: 'http://127.0.0.1:40000/proxy/tok/stream/${track.id}',
      ),
      audioSourceLoader: (track, pos, autoPlay) async {
        loadedIds.add(track.id);
      },
    );
    addTearDown(handler.disposeHandler);

    await handler.setRepeatMode(AudioServiceRepeatMode.all);
    await handler.setQueueAndPlay([trackA, trackB], initialIndex: 1);
    expect(handler.currentIndex, equals(1));
    expect(handler.currentTrack?.id, equals('track_b'));

    // Wrap from last track back to index 0 under LoopMode.all.
    await handler.handleTrackCompletedForTest();
    expect(handler.currentIndex, equals(0));
    expect(handler.currentTrack?.id, equals('track_a'));

    // Repeat the same track multiple times under LoopMode.one.
    await handler.setRepeatMode(AudioServiceRepeatMode.one);
    await handler.handleTrackCompletedForTest();
    await handler.handleTrackCompletedForTest();
    expect(handler.currentIndex, equals(0));
    expect(loadedIds, equals(['track_b', 'track_a', 'track_a', 'track_a']));
  });

  test('appendToQueue adds tracks and auto-advances into them on completion',
      () async {
    final loadedIds = <String>[];

    final handler = AudioPlayerHandler(
      attachAudioSession: false,
      onResolveStream: (track) async => track.copyWith(
        audioUrl: 'http://127.0.0.1:40000/proxy/tok/stream/${track.id}',
      ),
      audioSourceLoader: (track, pos, autoPlay) async {
        loadedIds.add(track.id);
      },
    );
    addTearDown(handler.disposeHandler);

    await handler.setQueueAndPlay([trackA], initialIndex: 0);
    await handler.appendToQueue(trackB);
    expect(handler.currentQueueTracks.map((t) => t.id), equals(['track_a', 'track_b']));

    await handler.handleTrackCompletedForTest();
    expect(handler.currentIndex, equals(1));
    expect(handler.currentTrack?.id, equals('track_b'));
    expect(loadedIds, equals(['track_a', 'track_b']));
  });

  test(
      'auto-play radio fetches and plays Up Next tracks when queue finishes under LoopMode.off',
      () async {
    final loadedIds = <String>[];
    final radioSeedIds = <String>[];
    const radioTrack = Track(
      id: 'radio_1',
      title: 'Radio Track 1',
      artist: 'Radio Artist',
      duration: Duration(minutes: 3),
    );

    final handler = AudioPlayerHandler(
      attachAudioSession: false,
      onResolveStream: (track) async => track.copyWith(
        audioUrl: 'http://127.0.0.1:40000/proxy/tok/stream/${track.id}',
      ),
      audioSourceLoader: (track, pos, autoPlay) async {
        loadedIds.add(track.id);
      },
      onFetchRadioTracks: (seedTrack) async {
        radioSeedIds.add(seedTrack.id);
        return [radioTrack];
      },
    );
    addTearDown(handler.disposeHandler);

    await handler.setRepeatMode(AudioServiceRepeatMode.none);
    await handler.setQueueAndPlay([trackA], initialIndex: 0);
    expect(handler.currentTrack?.id, equals('track_a'));

    await handler.handleTrackCompletedForTest();
    expect(radioSeedIds, equals(['track_a']));
    expect(handler.currentQueueTracks.map((t) => t.id),
        equals(['track_a', 'radio_1']));
    expect(handler.currentIndex, equals(1));
    expect(handler.currentTrack?.id, equals('radio_1'));
    expect(loadedIds, equals(['track_a', 'radio_1']));
  });
}
