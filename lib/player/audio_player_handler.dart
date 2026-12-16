import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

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
typedef AudioSourceLoader = Future<void> Function(
  Track track,
  Duration initialPosition,
  bool autoPlay,
);

/// Background audio handler wrapping [AudioPlayer] and [AudioService]
/// with gapless playback, crossfade transitions, sleep timer, and
/// automatic stream URL re-resolution on expiration.
class AudioPlayerHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  AudioPlayerHandler({
    this.onResolveStream,
    this.onRecoverStream,
    this.onFetchRadioTracks,
    this.onTrackStarted,
    this.onTrackResolving,
    AudioSourceLoader? audioSourceLoader,
    bool attachAudioSession = true,
  }) : _audioSourceLoader = audioSourceLoader {
    _init(attachAudioSession: attachAudioSession);
  }

  final AudioPlayer _player = AudioPlayer(
    audioLoadConfiguration: const AudioLoadConfiguration(
      androidLoadControl: AndroidLoadControl(
        minBufferDuration: Duration(seconds: 15),
        maxBufferDuration: Duration(seconds: 30),
        bufferForPlaybackDuration: Duration(milliseconds: 500),
        bufferForPlaybackAfterRebufferDuration: Duration(milliseconds: 1000),
        prioritizeTimeOverSizeThresholds: true,
      ),
      darwinLoadControl: DarwinLoadControl(
        preferredForwardBufferDuration: Duration(seconds: 15),
      ),
    ),
  );
  final AudioSourceLoader? _audioSourceLoader;
  final math.Random _random = math.Random();

  StreamUriResolver? onResolveStream;
  StreamUriResolver? onRecoverStream;
  Future<List<Track>> Function(Track track)? onFetchRadioTracks;
  FutureOr<void> Function(Track track)? onTrackStarted;
  void Function(Track? track)? onTrackResolving;

  final List<Track> _tracks = [];
  final Map<String, int> _recoveryAttempts = {};
  int _currentIndex = -1;
  int _loadGeneration = 0;
  int _completedHandledGeneration = -1;
  String? _prefetchedTrackId;
  int _crossfadeSeconds = 4;
  bool _gaplessEnabled = true;
  bool _loudnessNormalization = false;
  bool _isRecovering = false;
  bool _isAdvancing = false;
  double _baseVolume = 1.0;

  double get _effectiveVolume =>
      _loudnessNormalization ? (_baseVolume * 0.85) : _baseVolume;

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
  final BehaviorSubject<LoopMode> _loopModeSubject =
      BehaviorSubject<LoopMode>.seeded(LoopMode.off);
  final BehaviorSubject<bool> _shuffleSubject =
      BehaviorSubject<bool>.seeded(false);

  Stream<List<Track>> get tracksStream => _tracksSubject.stream;
  Stream<Track?> get currentTrackStream => _currentTrackSubject.stream;
  Stream<PlaybackTelemetry> get telemetryStream => _telemetrySubject.stream;
  Stream<Duration?> get sleepRemainingStream => _sleepRemainingSubject.stream;
  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<double> get volumeStream => _player.volumeStream;
  Stream<bool> get shuffleModeEnabledStream => _shuffleSubject.stream;
  Stream<LoopMode> get loopModeStream => _loopModeSubject.stream;

  Track? get currentTrack => _currentTrackSubject.valueOrNull;
  List<Track> get currentQueueTracks => List.unmodifiable(_tracks);
  bool get isPlaying => _player.playing;
  Duration get position => _player.position;
  int get currentIndex => _currentIndex >= 0 ? _currentIndex : 0;

  Future<void> _init({required bool attachAudioSession}) async {
    if (attachAudioSession) {
      try {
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
      } catch (e) {
        debugPrint('AudioPlayerHandler AudioSession init skipped: $e');
      }
    }

    _player.playbackEventStream.listen(
      _broadcastPlaybackState,
      onError: (Object error, StackTrace stackTrace) {
        _handlePlaybackError(error);
      },
    );

    _player.bufferedPositionStream.listen((buffered) {
      final pos = _player.position;
      final health =
          ((buffered - pos).inMilliseconds / 1000.0).clamp(0.0, 600.0);
      _telemetrySubject.add(
        _telemetrySubject.value.copyWith(bufferHealthSeconds: health),
      );
    });

    _player.positionStream.listen(_handlePositionUpdate);

    _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) {
        unawaited(_onTrackCompleted());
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
        queueIndex: _currentIndex >= 0 ? _currentIndex : null,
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

  void _handlePositionUpdate(Duration position) {
    _handleCrossfadeAtPosition(position);
    _maybePrefetchNextTrack(position);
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

  void _maybePrefetchNextTrack(Duration position) {
    if (onResolveStream == null || !_player.playing || _tracks.length <= 1) {
      return;
    }
    final duration = _player.duration;
    if (duration == null || duration <= Duration.zero) return;
    final remaining = duration - position;
    if (remaining <= Duration.zero) {
      return;
    }
    if (position < const Duration(seconds: 3) &&
        remaining > const Duration(seconds: 25)) {
      return;
    }

    final nextIdx = _peekNextSequentialIndex();
    if (nextIdx == null || nextIdx < 0 || nextIdx >= _tracks.length) return;
    final nextTrack = _tracks[nextIdx];
    if (_hasPlayableSource(nextTrack) || _prefetchedTrackId == nextTrack.id) {
      return;
    }

    _prefetchedTrackId = nextTrack.id;
    final gen = _loadGeneration;
    unawaited(
      Future<void>(() async {
        try {
          final fetched = await onResolveStream!(nextTrack);
          if (gen != _loadGeneration || fetched == null) return;
          final idx = _tracks.indexWhere((t) => t.id == nextTrack.id);
          if (idx != -1 && !_hasPlayableSource(_tracks[idx])) {
            _tracks[idx] = fetched;
            _tracksSubject.add(List.unmodifiable(_tracks));
          }
        } catch (e) {
          debugPrint('AudioPlayerHandler prefetch skipped for ${nextTrack.id}: $e');
        }
      }),
    );
  }

  int? _peekNextSequentialIndex() {
    if (_tracks.isEmpty) return null;
    if (_loopModeSubject.value == LoopMode.one) return _currentIndex;
    if (_shuffleSubject.value) return null;
    final base = _resolveCurrentIndex();
    if (base + 1 < _tracks.length) return base + 1;
    if (_loopModeSubject.value == LoopMode.all) return 0;
    return null;
  }

  int _resolveCurrentIndex() {
    if (_currentIndex >= 0 && _currentIndex < _tracks.length) {
      return _currentIndex;
    }
    final cur = currentTrack;
    if (cur != null) {
      final idx = _tracks.indexWhere((t) => t.id == cur.id);
      if (idx != -1) {
        _currentIndex = idx;
        return idx;
      }
    }
    return 0;
  }

  int? _computeNextIndex({required bool fromCompletion}) {
    if (_tracks.isEmpty) return null;
    final current = _resolveCurrentIndex();

    if (_tracks.length == 1) {
      if (!fromCompletion ||
          _loopModeSubject.value == LoopMode.all ||
          _loopModeSubject.value == LoopMode.one) {
        return 0;
      }
      return null;
    }

    if (_shuffleSubject.value) {
      var candidate = _random.nextInt(_tracks.length - 1);
      if (candidate >= current) candidate += 1;
      return candidate;
    }

    if (current + 1 < _tracks.length) {
      return current + 1;
    }

    if (!fromCompletion || _loopModeSubject.value == LoopMode.all) {
      return 0;
    }
    return null;
  }

  Future<void> _onTrackCompleted() async {
    if (_isAdvancing || _isRecovering || _tracks.isEmpty) return;
    if (_completedHandledGeneration == _loadGeneration) return;
    _completedHandledGeneration = _loadGeneration;
    _isAdvancing = true;

    try {
      final loopMode = _loopModeSubject.value;
      if (loopMode == LoopMode.one) {
        _loadGeneration++;
        await _resetVolume();
        if (_audioSourceLoader != null) {
          final track = currentTrack ?? _tracks[_resolveCurrentIndex()];
          await _audioSourceLoader(track, Duration.zero, true);
        } else {
          await _player.seek(Duration.zero);
          unawaited(_player.play());
        }
        return;
      }

      final nextIdx = _computeNextIndex(fromCompletion: true);
      if (nextIdx == null) {
        final fetchRadio = onFetchRadioTracks;
        if (fetchRadio != null) {
          final seed = currentTrack ?? _tracks[_resolveCurrentIndex()];
          final radio = await fetchRadio(seed);
          final existingIds = _tracks.map((t) => t.id).toSet();
          final fresh = radio
              .where((t) => t.id.isNotEmpty && !existingIds.contains(t.id))
              .take(15)
              .toList();
          if (fresh.isNotEmpty) {
            final startIdx = _tracks.length;
            _tracks.addAll(fresh);
            _tracksSubject.add(List.unmodifiable(_tracks));
            queue.add(_tracks.map((t) => t.toMediaItem()).toList());
            await _playTrackAtQueueIndex(startIdx, autoAdvanceOnFailure: true);
            return;
          }
        }
        if (_audioSourceLoader == null) {
          await _player.seek(Duration.zero);
          await pause();
        }
        return;
      }

      if (_tracks.length == 1 && nextIdx == _resolveCurrentIndex()) {
        _loadGeneration++;
        await _resetVolume();
        if (_audioSourceLoader != null) {
          await _audioSourceLoader(_tracks[0], Duration.zero, true);
        } else {
          await _player.seek(Duration.zero);
          unawaited(_player.play());
        }
        return;
      }

      await _playTrackAtQueueIndex(nextIdx, autoAdvanceOnFailure: true);
    } catch (e) {
      debugPrint('AudioPlayerHandler auto-advance error: $e');
    } finally {
      _isAdvancing = false;
    }
  }

  @visibleForTesting
  Future<void> handleTrackCompletedForTest() => _onTrackCompleted();

  Future<void> _resetVolume() async {
    if (_audioSourceLoader != null) return;
    try {
      await _player.setVolume(_effectiveVolume);
    } catch (_) {}
  }

  Future<void> _loadTrackAudio(
    Track track, {
    required Duration initialPosition,
    required bool autoPlay,
  }) async {
    if (_audioSourceLoader != null) {
      await _audioSourceLoader(track, initialPosition, autoPlay);
      return;
    }

    if ((_player.volume - _effectiveVolume).abs() > 0.01) {
      unawaited(_resetVolume());
    }
    if (autoPlay) {
      unawaited(play());
    }
    await _player.setAudioSource(
      _buildAudioSource(track),
      initialPosition: initialPosition,
    );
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
          _currentIndex = idx;
          _tracksSubject.add(List.unmodifiable(_tracks));
        }
        _currentTrackSubject.add(refreshed);
        mediaItem.add(refreshed.toMediaItem());
        _updateTelemetryForTrack(refreshed);

        await _loadTrackAudio(
          refreshed,
          initialPosition: lastPos,
          autoPlay: true,
        );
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
    final gen = ++_loadGeneration;
    _completedHandledGeneration = -1;
    _prefetchedTrackId = null;
    _recoveryAttempts.clear();

    final safeIndex = initialIndex.clamp(0, tracks.length - 1);
    _tracks
      ..clear()
      ..addAll(tracks);
    _currentIndex = safeIndex;

    // Resolve ONLY the active track upfront to avoid rate-limiting and delay.
    var active = _tracks[safeIndex];
    if (!_hasPlayableSource(active) && onResolveStream != null) {
      final fetched = await onResolveStream!(active);
      if (gen != _loadGeneration) return;
      if (fetched != null) {
        active = fetched;
        _tracks[safeIndex] = active;
      }
    }

    if (!_hasPlayableSource(active)) {
      throw StateError(
        'Unable to resolve playable audio stream for "${active.title}".',
      );
    }

    _tracksSubject.add(List.unmodifiable(_tracks));
    queue.add(_tracks.map((t) => t.toMediaItem()).toList());

    _currentTrackSubject.add(active);
    mediaItem.add(active.toMediaItem());
    _updateTelemetryForTrack(active);

    await _loadTrackAudio(
      active,
      initialPosition: Duration.zero,
      autoPlay: autoPlay,
    );
  }

  bool _hasPlayableSource(Track track) {
    final local = track.localPath;
    if (local != null && local.isNotEmpty && File(local).existsSync()) {
      return true;
    }
    final url = track.audioUrl;
    return url != null && url.isNotEmpty;
  }

  Future<void> _playTrackAtQueueIndex(
    int index, {
    bool autoAdvanceOnFailure = false,
  }) async {
    if (index < 0 || index >= _tracks.length) return;
    final gen = ++_loadGeneration;
    _completedHandledGeneration = -1;
    _prefetchedTrackId = null;

    final maxAttempts = autoAdvanceOnFailure ? math.min(3, _tracks.length) : 1;
    var candidateIdx = index;

    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      if (gen != _loadGeneration) return;
      if (candidateIdx < 0 || candidateIdx >= _tracks.length) return;

      var track = _tracks[candidateIdx];
      _currentIndex = candidateIdx;
      _recoveryAttempts.remove(track.id);
      _currentTrackSubject.add(track);
      mediaItem.add(track.toMediaItem());
      _updateTelemetryForTrack(track);

      try {
        if (!_hasPlayableSource(track) && onResolveStream != null) {
          onTrackResolving?.call(track);
          final fetched = await onResolveStream!(track);
          if (gen != _loadGeneration) return;
          if (fetched != null) {
            track = fetched;
            _tracks[candidateIdx] = track;
            _tracksSubject.add(List.unmodifiable(_tracks));
          }
        }

        if (_hasPlayableSource(track)) {
          _currentTrackSubject.add(track);
          mediaItem.add(track.toMediaItem());
          _updateTelemetryForTrack(track);

          await _loadTrackAudio(
            track,
            initialPosition: Duration.zero,
            autoPlay: true,
          );
          if (gen != _loadGeneration) return;
          onTrackResolving?.call(null);
          unawaited(Future<void>.sync(() => onTrackStarted?.call(track)));
          return;
        }
      } catch (e) {
        debugPrint(
          'AudioPlayerHandler failed loading "${track.title}" (attempt ${attempt + 1}/$maxAttempts): $e',
        );
      } finally {
        if (gen == _loadGeneration) {
          onTrackResolving?.call(null);
        }
      }

      if (!autoAdvanceOnFailure) return;
      final next = candidateIdx + 1;
      if (next < _tracks.length) {
        candidateIdx = next;
      } else if (_loopModeSubject.value == LoopMode.all) {
        candidateIdx = 0;
      } else {
        return;
      }
    }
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
    _tracks.add(track);
    _tracksSubject.add(List.unmodifiable(_tracks));
    queue.add(_tracks.map((t) => t.toMediaItem()).toList());

    if (_tracks.length == 1 && currentTrack == null) {
      await _playTrackAtQueueIndex(0);
    }
  }

  @override
  Future<void> removeQueueItemAt(int index) async {
    if (index < 0 || index >= _tracks.length || _tracks.length <= 1) return;
    _tracks.removeAt(index);
    if (index < _currentIndex) {
      _currentIndex -= 1;
    } else if (_currentIndex >= _tracks.length) {
      _currentIndex = _tracks.length - 1;
    }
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
    if (_currentIndex == oldIndex) {
      _currentIndex = newIndex;
    } else if (oldIndex < _currentIndex && newIndex >= _currentIndex) {
      _currentIndex -= 1;
    } else if (oldIndex > _currentIndex && newIndex <= _currentIndex) {
      _currentIndex += 1;
    }
    _tracksSubject.add(List.unmodifiable(_tracks));
    queue.add(_tracks.map((t) => t.toMediaItem()).toList());
  }

  Future<void> setVolume(double volume) async {
    _baseVolume = volume.clamp(0.0, 1.0);
    await _player.setVolume(_effectiveVolume);
  }

  Future<void> setSkipSilenceEnabled(bool enabled) async {
    try {
      await _player.setSkipSilenceEnabled(enabled);
    } catch (_) {}
  }

  Future<void> setLoudnessNormalization(bool enabled) async {
    _loudnessNormalization = enabled;
    await _resetVolume();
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
    final nextIdx = _computeNextIndex(fromCompletion: false);
    if (nextIdx == null) return;
    await _playTrackAtQueueIndex(nextIdx, autoAdvanceOnFailure: true);
  }

  @override
  Future<void> skipToPrevious() async {
    if (_tracks.isEmpty) return;
    if (_audioSourceLoader == null &&
        _player.position > const Duration(seconds: 3)) {
      await _player.seek(Duration.zero);
      unawaited(play());
      return;
    }
    final current = _resolveCurrentIndex();
    final prevIdx = current <= 0 ? _tracks.length - 1 : current - 1;
    await _playTrackAtQueueIndex(prevIdx);
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    await _playTrackAtQueueIndex(index);
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final enabled = shuffleMode != AudioServiceShuffleMode.none;
    _shuffleSubject.add(enabled);
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    final mode = switch (repeatMode) {
      AudioServiceRepeatMode.none => LoopMode.off,
      AudioServiceRepeatMode.one => LoopMode.one,
      AudioServiceRepeatMode.all || AudioServiceRepeatMode.group => LoopMode.all,
    };
    _loopModeSubject.add(mode);

    // Keep ExoPlayer in LoopMode.off for LoopMode.all so ProcessingState.completed
    // fires at track end and AudioPlayerHandler advances to the next queue item.
    if (_audioSourceLoader == null) {
      await _player.setLoopMode(
        mode == LoopMode.one ? LoopMode.one : LoopMode.off,
      );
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
    await _loopModeSubject.close();
    await _shuffleSubject.close();
  }
}
