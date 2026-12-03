import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../../core/models/track.dart';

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
/// with optional authenticated cookie injection and URL refresh handling.
class StreamResolver {
  StreamResolver({
    YoutubeExplode? yt,
    String Function()? cookieBuilder,
  }) : _yt = yt ??
            YoutubeExplode(
              httpClient: YoutubeHttpClient(_CookieHttpClient(cookieBuilder)),
            );

  final YoutubeExplode _yt;
  final Map<String, _CachedStream> _cache = {};
  String? lastError;
  bool lastWasRateLimited = false;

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
      if (cached != null && !cached.isExpired) {
        return cached.track;
      }
    }

    try {
      final manifest = await _yt.videos.streamsClient.getManifest(track.id);
      final audioStreams = manifest.audioOnly.toList();
      if (audioStreams.isEmpty) {
        lastError = 'No audio-only streams available for "${track.title}".';
        return null;
      }

      audioStreams.sort((a, b) {
        final aIsOpus = a.codec.mimeType.contains('webm');
        final bIsOpus = b.codec.mimeType.contains('webm');
        if (preferOpus && aIsOpus != bIsOpus) {
          return aIsOpus ? -1 : 1;
        }
        return b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond);
      });

      final best = audioStreams.first;
      final isOpus = best.codec.mimeType.contains('webm');
      final codecName = isOpus ? 'Opus' : 'AAC-LC';
      final sampleRate = isOpus ? 48000 : 44100;
      final kbps = (best.bitrate.bitsPerSecond / 1000).round();

      final resolved = track.copyWith(
        audioUrl: best.url.toString(),
        codec: codecName,
        bitrateKbps: kbps,
        sampleRateHz: sampleRate,
        bitDepth: 16,
        streamSource: isOpus
            ? 'YouTube InnerTube • WebM/Opus'
            : 'YouTube InnerTube • MP4A/AAC',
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
    _yt.close();
  }
}
