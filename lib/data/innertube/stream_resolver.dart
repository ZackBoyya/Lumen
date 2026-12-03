import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../../core/models/track.dart';
import 'local_stream_proxy.dart';

class _CachedStream {
  const _CachedStream({required this.track, required this.expiresAt});

  final Track track;
  final DateTime expiresAt;

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

class _CookieHttpClient extends http.BaseClient {
  _CookieHttpClient(this._cookieBuilder);

  final String Function()? _cookieBuilder;
  final http.Client _inner = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final cookie = _cookieBuilder?.call() ?? '';
    if (cookie.isNotEmpty) {
      request.headers['Cookie'] = cookie;
    }
    return _inner.send(request);
  }

  @override
  void close() {
    _inner.close();
    super.close();
  }
}

/// Resolves direct audio-only streams (`opus`/`m4a`) via `youtube_explode_dart`
/// and serves them through [LocalStreamProxy] so ExoPlayer never hits 403/header issues.
class StreamResolver {
  StreamResolver({
    YoutubeExplode? yt,
    this._cookieBuilder,
  }) : _ytOverride = yt;

  final String Function()? _cookieBuilder;
  final YoutubeExplode? _ytOverride;
  YoutubeHttpClient? _httpClient;
  YoutubeExplode? _ytInstance;
  LocalStreamProxy? _proxyInstance;

  final Map<String, _CachedStream> _cache = {};
  String? lastError;
  bool lastWasRateLimited = false;

  YoutubeHttpClient get httpClient =>
      _httpClient ??= YoutubeHttpClient(_CookieHttpClient(_cookieBuilder));

  YoutubeExplode get _yt =>
      _ytInstance ??= _ytOverride ?? YoutubeExplode(httpClient: httpClient);

  LocalStreamProxy get _proxy => _proxyInstance ??= LocalStreamProxy(yt: _yt);

  Future<Track?> resolveTrackStream(
    Track track, {
    bool preferOpus = true,
    bool forceRefresh = false,
  }) async {
    lastError = null;
    lastWasRateLimited = false;

    if (track.localPath != null && File(track.localPath!).existsSync()) {
      return track;
    }

    if (!forceRefresh) {
      final cached = _cache[track.id];
      final cachedUrl = cached?.track.audioUrl ?? '';
      if (cached != null &&
          !cached.isExpired &&
          _proxyInstance != null &&
          cachedUrl.startsWith('http://127.0.0.1:')) {
        debugPrint('StreamResolver (cached): ${track.id} -> $cachedUrl');
        return cached.track;
      }
    }

    try {
      final clientsToTry = <List<YoutubeApiClient>>[
        [YoutubeApiClient.androidSdkless],
        [YoutubeApiClient.androidVr],
        [YoutubeApiClient.ios],
        [YoutubeApiClient.tv],
        [YoutubeApiClient.android],
      ];

      AudioOnlyStreamInfo? best;
      for (final clients in clientsToTry) {
        try {
          final manifest = await _yt.videos.streamsClient.getManifest(
            track.id,
            ytClients: clients,
          );
          final audioStreams = manifest.audioOnly.toList();
          if (audioStreams.isEmpty) continue;

          audioStreams.sort((a, b) {
            final aIsOpus = a.codec.mimeType.contains('webm');
            final bIsOpus = b.codec.mimeType.contains('webm');
            if (preferOpus && aIsOpus != bIsOpus) {
              return aIsOpus ? -1 : 1;
            }
            return b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond);
          });

          best = audioStreams.first;
          break;
        } on RequestLimitExceededException {
          rethrow;
        } catch (_) {
          continue;
        }
      }

      if (best == null) {
        lastError = 'No playable audio streams available for "${track.title}".';
        return null;
      }

      final proxyUri = await _proxy.registerAndGetUri(best);
      debugPrint(
        'StreamResolver: ${track.id} -> ${best.codec.mimeType} ${best.bitrate} client=${best.url.queryParameters['c']} size=${best.size.totalBytes} proxy=$proxyUri',
      );
      final isOpus = best.codec.mimeType.contains('webm');
      final codecName = isOpus ? 'Opus' : 'AAC-LC';
      final sampleRate = isOpus ? 48000 : 44100;
      final kbps = (best.bitrate.bitsPerSecond / 1000).round();

      final resolved = track.copyWith(
        audioUrl: proxyUri.toString(),
        codec: codecName,
        bitrateKbps: kbps,
        sampleRateHz: sampleRate,
        bitDepth: 16,
        streamSource: isOpus
            ? 'YouTube InnerTube • WebM/Opus'
            : 'YouTube InnerTube • MP4A/AAC',
        streamSizeBytes: best.size.totalBytes,
        streamMimeType: best.codec.mimeType,
      );

      _cache[track.id] = _CachedStream(
        track: resolved,
        expiresAt: DateTime.now().add(const Duration(hours: 5)),
      );
      return resolved;
    } on RequestLimitExceededException {
      lastWasRateLimited = true;
      lastError =
          'YouTube rate-limited this network. Sign in to YouTube Music (top-right icon) to play.';
      return null;
    } catch (e) {
      lastError = 'Could not load audio stream for "${track.title}".';
      return null;
    }
  }

  void invalidate(String trackId) {
    _cache.remove(trackId);
  }

  void dispose() {
    _proxyInstance?.dispose();
    _ytInstance?.close();
  }
}
