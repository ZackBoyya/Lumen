import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rxdart/rxdart.dart';

import '../core/models/track.dart';

/// Live stream telemetry for the Stats for Nerds overlay.
class PlaybackTelemetry {
  const PlaybackTelemetry({
    this.codec = 'Opus',
    this.bitrateKbps = 160,
    this.sampleRateHz = 48000,
    this.bitDepth = 16,
    this.streamSource = 'YouTube Music',
    this.bufferHealthSeconds = 0.0,
    this.speed = 1.0,
    this.crossfadeSeconds = 0,
    this.gaplessEnabled = true,
  });

  final String codec;
  final int bitrateKbps;
  final int sampleRateHz;
  final int bitDepth;
  final String streamSource;
  final double bufferHealthSeconds;
  final double speed;
  final int crossfadeSeconds;
  final bool gaplessEnabled;

  PlaybackTelemetry copyWith({
    String? codec,
    int? bitrateKbps,
    int? sampleRateHz,
    int? bitDepth,
    String? streamSource,
    double? bufferHealthSeconds,
    double? speed,
    int? crossfadeSeconds,
    bool? gaplessEnabled,
  }) {
    return PlaybackTelemetry(
      codec: codec ?? this.codec,
      bitrateKbps: bitrateKbps ?? this.bitrateKbps,
      sampleRateHz: sampleRateHz ?? this.sampleRateHz,
      bitDepth: bitDepth ?? this.bitDepth,
      streamSource: streamSource ?? this.streamSource,
      bufferHealthSeconds: bufferHealthSeconds ?? this.bufferHealthSeconds,
      speed: speed ?? this.speed,
      crossfadeSeconds: crossfadeSeconds ?? this.crossfadeSeconds,
      gaplessEnabled: gaplessEnabled ?? this.gaplessEnabled,
    );
  }
}

typedef StreamUriResolver = Future<Track?> Function(Track track);

/// Background audio handler wrapping [AudioPlayer] and [AudioService]
/// with gapless playback, crossfade transitions, sleep timer, and
/// automatic stream URL re-resolution on expiration.
class AudioPlayerHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  AudioPlayerHandler({this.onResolveStream, this.onRecoverStream}) {
    _init();
  }

  final AudioPlayer _player = AudioPlayer();
  final ConcatenatingAudioSource _playlist = ConcatenatingAudioSource(
    useLazyPreparation: true,
    children: [],
  );

  StreamUriResolver? onResolveStream;
  StreamUriResolver? onRecoverStream;

  final List<Track> _tracks = [];
  final Map<String, int> _recoveryAttempts = {};
  int _crossfadeSeconds = 4;
  bool _gaplessEnabled = true;
  bool _isRecovering = false;
  double _baseVolume = 1.0;

  Timer? _sleepTimer;
  Timer? _sleepCountdownTimer;
  DateTime? _sleepEndAt;

  final BehaviorSubject<List<Track>> _tracksSubject =
      BehaviorSubject<List<Track>>.seeded(const []);
  final BehaviorSubject<Track?> _currentTrackSubject =
      BehaviorSubject<Track?>.seeded(null);
  final BehaviorSubject<PlaybackTelemetry> _telemetrySubject =
      BehaviorSubject<PlaybackTelemetry>.seeded(const PlaybackTelemetry());
  final BehaviorSubject<Duration?> _sleepRemainingSubject =
      BehaviorSubject<Duration?>.seeded(null);

  Stream<List<Track>> get tracksStream => _tracksSubject.stream;
  Stream<Track?> get currentTrackStream => _currentTrackSubject.stream;
  Stream<PlaybackTelemetry> get telemetryStream => _telemetrySubject.stream;
  Stream<Duration?> get sleepRemainingStream => _sleepRemainingSubject.stream;
  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<double> get volumeStream => _player.volumeStream;
  Stream<bool> get shuffleModeEnabledStream => _player.shuffleModeEnabledStream;
  Stream<LoopMode> get loopModeStream => _player.loopModeStream;

  Track? get currentTrack => _currentTrackSubject.valueOrNull;
  List<Track> get currentQueueTracks => List.unmodifiable(_tracks);
  bool get isPlaying => _player.playing;
  Duration get position => _player.position;
  int get currentIndex => _player.currentIndex ?? 0;

  Future<void> _init() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());

    session.interruptionEventStream.listen((event) {
      if (event.begin) {
        switch (event.type) {
          case AudioInterruptionType.duck:
            _player.setVolume((_baseVolume * 0.35).clamp(0.0, 1.0));
            break;
          case AudioInterruptionType.pause:
          case AudioInterruptionType.unknown:
            pause();
            break;
        }
      } else {
        switch (event.type) {
          case AudioInterruptionType.duck:
            _player.setVolume(_baseVolume);
            break;
          case AudioInterruptionType.pause:
            play();
            break;
          case AudioInterruptionType.unknown:
            break;
        }
      }
    });

    session.becomingNoisyEventStream.listen((_) {
      pause();
    });

    _player.playbackEventStream.listen(
      _broadcastPlaybackState,
      onError: (Object error, StackTrace stackTrace) {
        _handlePlaybackError(error);
      },
    );

    _player.currentIndexStream.listen((index) {
      if (index != null && index >= 0 && index < _tracks.length) {
        final track = _tracks[index];
        _currentTrackSubject.add(track);
        mediaItem.add(track.toMediaItem());
        _updateTelemetryForTrack(track);
      }
    });

    _player.bufferedPositionStream.listen((buffered) {
      final pos = _player.position;
      final health = ((buffered - pos).inMilliseconds / 1000.0).clamp(0.0, 600.0);
      _telemetrySubject.add(
        _telemetrySubject.value.copyWith(bufferHealthSeconds: health),
      );
    });

    _player.positionStream.listen(_handleCrossfadeAtPosition);

    _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) {
        if (_tracks.length > 1) {
          skipToNext();
        } else {
          _player.seek(Duration.zero);
          pause();
        }
      }
    });
  }

  void _broadcastPlaybackState(PlaybackEvent event) {
    final playing = _player.playing;
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.stop,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
          MediaAction.skipToNext,
          MediaAction.skipToPrevious,
          MediaAction.setSpeed,
        },
        androidCompactActionIndices: const [0, 1, 3],
        processingState: const {
          ProcessingState.idle: AudioProcessingState.idle,
          ProcessingState.loading: AudioProcessingState.loading,
          ProcessingState.buffering: AudioProcessingState.buffering,
          ProcessingState.ready: AudioProcessingState.ready,
          ProcessingState.completed: AudioProcessingState.completed,
        }[_player.processingState]!,
        playing: playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
        queueIndex: event.currentIndex,
      ),
    );
  }

  void _updateTelemetryForTrack(Track track) {
    _telemetrySubject.add(
      _telemetrySubject.value.copyWith(
        codec: track.codec,
        bitrateKbps: track.bitrateKbps,
        sampleRateHz: track.sampleRateHz,
        bitDepth: track.bitDepth,
        streamSource: track.streamSource,
        speed: _player.speed,
        crossfadeSeconds: _crossfadeSeconds,
        gaplessEnabled: _gaplessEnabled,
      ),
    );
  }

  void _handleCrossfadeAtPosition(Duration position) {
    if (_crossfadeSeconds <= 0 || !_player.playing) return;
    final duration = _player.duration;
    if (duration == null || duration.inSeconds <= _crossfadeSeconds * 2) return;

    final remainingMs = (duration - position).inMilliseconds;
    final fadeWindowMs = _crossfadeSeconds * 1000;

    if (remainingMs > 0 && remainingMs <= fadeWindowMs) {
      final ratio = (remainingMs / fadeWindowMs).clamp(0.15, 1.0);
      _player.setVolume(_baseVolume * ratio);
    } else if (position.inMilliseconds < fadeWindowMs) {
      final ratio = (position.inMilliseconds / fadeWindowMs).clamp(0.25, 1.0);
      _player.setVolume(_baseVolume * ratio);
    } else if ((_player.volume - _baseVolume).abs() > 0.02) {
      _player.setVolume(_baseVolume);
    }
  }

  Future<void> _handlePlaybackError(Object error) async {
    debugPrint('AudioPlayerHandler playback error: $error');
    if (_isRecovering) return;
    final track = currentTrack;
    final recover = onRecoverStream ?? onResolveStream;
    if (track == null || track.isLocal || recover == null) return;

    final attempts = _recoveryAttempts[track.id] ?? 0;
    if (attempts >= 2) {
      debugPrint(
        'AudioPlayerHandler: stopping recovery after $attempts attempts for ${track.id}',
      );
      return;
    }
    _recoveryAttempts[track.id] = attempts + 1;

    _isRecovering = true;
    try {
      final lastPos = _player.position;
      final refreshed = await recover(track.copyWith(audioUrl: null));
      if (refreshed != null && refreshed.audioUrl != null) {
        final idx = _tracks.indexWhere((t) => t.id == track.id);
        if (idx != -1) {
          _tracks[idx] = refreshed;
          _tracksSubject.add(List.unmodifiable(_tracks));
        }
        _currentTrackSubject.add(refreshed);
        mediaItem.add(refreshed.toMediaItem());
        _updateTelemetryForTrack(refreshed);

        await _player.setAudioSource(
          _buildAudioSource(refreshed),
          initialPosition: lastPos,
        );
        unawaited(_player.play());
      }
    } catch (e) {
      debugPrint('AudioPlayerHandler recovery failed: $e');
    } finally {
      _isRecovering = false;
    }
  }

  AudioSource _buildAudioSource(Track track) {
    final local = track.localPath;
    if (local != null && local.isNotEmpty && File(local).existsSync()) {
      return AudioSource.file(local, tag: track.toMediaItem());
    }
    final url = track.audioUrl;
    if (url != null && url.isNotEmpty) {
      return AudioSource.uri(Uri.parse(url), tag: track.toMediaItem());
    }
    throw StateError('Track ${track.id} has no playable audio source.');
  }

  Future<void> setQueueAndPlay(
    List<Track> tracks, {
    int initialIndex = 0,
    bool autoPlay = true,
  }) async {
    if (tracks.isEmpty) return;
    _recoveryAttempts.clear();

    final safeIndex = initialIndex.clamp(0, tracks.length - 1);
    _tracks
      ..clear()
      ..addAll(tracks);

    // Resolve ONLY the active track upfront to avoid rate-limiting and delay.
    var active = _tracks[safeIndex];
    if (!_hasPlayableSource(active) && onResolveStream != null) {
      final fetched = await onResolveStream!(active);
      if (fetched != null) {
        active = fetched;
        _tracks[safeIndex] = active;
      }
    }

    if (!_hasPlayableSource(active)) {
      throw StateError('Unable to resolve playable audio stream for "${active.title}".');
    }

    _tracksSubject.add(List.unmodifiable(_tracks));
    queue.add(_tracks.map((t) => t.toMediaItem()).toList());

    _currentTrackSubject.add(active);
    mediaItem.add(active.toMediaItem());
    _updateTelemetryForTrack(active);

    await _player.setAudioSource(
      _buildAudioSource(active),
      initialPosition: Duration.zero,
    );

    if (autoPlay) {
      unawaited(play());
    }
  }

  bool _hasPlayableSource(Track track) {
    final local = track.localPath;
    if (local != null && local.isNotEmpty && File(local).existsSync()) {
      return true;
    }
    final url = track.audioUrl;
    return url != null && url.isNotEmpty;
  }

  Future<void> _playTrackAtQueueIndex(int index) async {
    if (index < 0 || index >= _tracks.length) return;
    var track = _tracks[index];
    _recoveryAttempts.remove(track.id);
    if (!_hasPlayableSource(track) && onResolveStream != null) {
      final fetched = await onResolveStream!(track);
      if (fetched != null) {
        track = fetched;
        _tracks[index] = track;
        _tracksSubject.add(List.unmodifiable(_tracks));
      }
    }
    if (!_hasPlayableSource(track)) return;

    _currentTrackSubject.add(track);
    mediaItem.add(track.toMediaItem());
    _updateTelemetryForTrack(track);

    await _player.setAudioSource(
      _buildAudioSource(track),
      initialPosition: Duration.zero,
    );
    unawaited(play());
  }

  Future<void> playTrack(Track track) async {
    final existingIdx = _tracks.indexWhere((t) => t.id == track.id);
    if (existingIdx != -1) {
      await skipToQueueItem(existingIdx);
      return;
    }
    await setQueueAndPlay([track, ..._tracks], initialIndex: 0);
  }

  Future<void> appendToQueue(Track track) async {
    var readyTrack = track;
    if ((readyTrack.localPath == null ||
            !File(readyTrack.localPath!).existsSync()) &&
        (readyTrack.audioUrl == null || readyTrack.audioUrl!.isEmpty) &&
        onResolveStream != null) {
      readyTrack = (await onResolveStream!(readyTrack)) ?? readyTrack;
    }
    if ((readyTrack.localPath == null ||
            !File(readyTrack.localPath!).existsSync()) &&
        (readyTrack.audioUrl == null || readyTrack.audioUrl!.isEmpty)) {
      return;
    }

    _tracks.add(readyTrack);
    _tracksSubject.add(List.unmodifiable(_tracks));
    queue.add(_tracks.map((t) => t.toMediaItem()).toList());
    await _playlist.add(_buildAudioSource(readyTrack));
  }

  @override
  Future<void> removeQueueItemAt(int index) async {
    if (index < 0 || index >= _tracks.length || _tracks.length <= 1) return;
    _tracks.removeAt(index);
    _tracksSubject.add(List.unmodifiable(_tracks));
    queue.add(_tracks.map((t) => t.toMediaItem()).toList());
  }

  Future<void> moveQueueItem(int oldIndex, int newIndex) async {
    if (oldIndex < 0 ||
        oldIndex >= _tracks.length ||
        newIndex < 0 ||
        newIndex >= _tracks.length ||
        oldIndex == newIndex) {
      return;
    }
    final moved = _tracks.removeAt(oldIndex);
    _tracks.insert(newIndex, moved);
    _tracksSubject.add(List.unmodifiable(_tracks));
    queue.add(_tracks.map((t) => t.toMediaItem()).toList());
  }

  Future<void> setVolume(double volume) async {
    _baseVolume = volume.clamp(0.0, 1.0);
    await _player.setVolume(_baseVolume);
  }

  Future<void> setCrossfadeSeconds(int seconds) async {
    _crossfadeSeconds = seconds.clamp(0, 12);
    _telemetrySubject.add(
      _telemetrySubject.value.copyWith(crossfadeSeconds: _crossfadeSeconds),
    );
  }

  Future<void> setGaplessEnabled(bool enabled) async {
    _gaplessEnabled = enabled;
    _telemetrySubject.add(
      _telemetrySubject.value.copyWith(gaplessEnabled: enabled),
    );
  }

  void startSleepTimer(Duration duration) {
    cancelSleepTimer();
    _sleepEndAt = DateTime.now().add(duration);
    _sleepRemainingSubject.add(duration);

    _sleepTimer = Timer(duration, () {
      pause();
      cancelSleepTimer();
    });

    _sleepCountdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final end = _sleepEndAt;
      if (end == null) return;
      final remaining = end.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        _sleepRemainingSubject.add(null);
      } else {
        _sleepRemainingSubject.add(remaining);
      }
    });
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepCountdownTimer?.cancel();
    _sleepTimer = null;
    _sleepCountdownTimer = null;
    _sleepEndAt = null;
    _sleepRemainingSubject.add(null);
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setSpeed(double speed) async {
    final clamped = speed.clamp(0.5, 2.0);
    await _player.setSpeed(clamped);
    _telemetrySubject.add(_telemetrySubject.value.copyWith(speed: clamped));
  }

  @override
  Future<void> skipToNext() async {
    if (_tracks.isEmpty) return;
    final current = _tracks.indexWhere((t) => t.id == currentTrack?.id);
    final nextIdx = current < 0 ? 0 : (current + 1) % _tracks.length;
    await _playTrackAtQueueIndex(nextIdx);
  }

  @override
  Future<void> skipToPrevious() async {
    if (_tracks.isEmpty) return;
    if (_player.position > const Duration(seconds: 3)) {
      await _player.seek(Duration.zero);
      await play();
      return;
    }
    final current = _tracks.indexWhere((t) => t.id == currentTrack?.id);
    final prevIdx =
        current <= 0 ? _tracks.length - 1 : current - 1;
    await _playTrackAtQueueIndex(prevIdx);
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    await _playTrackAtQueueIndex(index);
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final enabled = shuffleMode != AudioServiceShuffleMode.none;
    await _player.setShuffleModeEnabled(enabled);
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    switch (repeatMode) {
      case AudioServiceRepeatMode.none:
        await _player.setLoopMode(LoopMode.off);
        break;
      case AudioServiceRepeatMode.one:
        await _player.setLoopMode(LoopMode.one);
        break;
      case AudioServiceRepeatMode.all:
      case AudioServiceRepeatMode.group:
        await _player.setLoopMode(LoopMode.all);
        break;
    }
  }

  @override
  Future<void> stop() async {
    cancelSleepTimer();
    await _player.stop();
    await super.stop();
  }

  Future<void> disposeHandler() async {
    cancelSleepTimer();
    await _player.dispose();
    await _tracksSubject.close();
    await _currentTrackSubject.close();
    await _telemetrySubject.close();
    await _sleepRemainingSubject.close();
  }
}
