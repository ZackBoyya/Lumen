import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/track.dart';
import '../../core/network/dio_client.dart';
import '../../player/player_providers.dart';
import 'lrc_parser.dart';

class LyricsResult {
  const LyricsResult({
    this.syncedLines = const [],
    this.plainLyrics = '',
  });

  final List<LyricLine> syncedLines;
  final String plainLyrics;

  bool get isSynced => syncedLines.isNotEmpty;
  bool get isEmpty => syncedLines.isEmpty && plainLyrics.trim().isEmpty;
}

/// Fetches synced and plain lyrics from LRCLIB (`https://lrclib.net/api`).
class LyricsService {
  LyricsService({Dio? dio}) : _dio = dio ?? DioClient.createGeneralDio();

  final Dio _dio;
  final Map<String, LyricsResult> _cache = {};

  Future<LyricsResult> fetchLyrics(Track track) async {
    final cached = _cache[track.id];
    if (cached != null) return cached;

    try {
      final response = await _dio.get<Map<String, dynamic>>(
        'https://lrclib.net/api/get',
        queryParameters: <String, dynamic>{
          'track_name': track.title,
          'artist_name': track.artist,
          if (track.album.isNotEmpty) 'album_name': track.album,
          if (track.duration.inSeconds > 0)
            'duration': track.duration.inSeconds,
        },
      );
      final result = _parsePayload(response.data);
      if (!result.isEmpty) {
        _cache[track.id] = result;
        return result;
      }
    } on DioException catch (_) {
      // Fall through to fuzzy search when exact match returns 404 or fails.
    }

    try {
      final searchResp = await _dio.get<List<dynamic>>(
        'https://lrclib.net/api/search',
        queryParameters: <String, dynamic>{
          'q': '${track.artist} ${track.title}',
        },
      );
      final items = searchResp.data;
      if (items != null && items.isNotEmpty) {
        for (final item in items) {
          if (item is! Map<String, dynamic>) continue;
          final parsed = _parsePayload(item);
          if (parsed.isSynced) {
            _cache[track.id] = parsed;
            return parsed;
          }
        }
        final first = items.first;
        if (first is Map<String, dynamic>) {
          final parsed = _parsePayload(first);
          _cache[track.id] = parsed;
          return parsed;
        }
      }
    } catch (_) {
      // Return empty result gracefully.
    }

    return const LyricsResult();
  }

  LyricsResult _parsePayload(Map<String, dynamic>? data) {
    if (data == null) return const LyricsResult();
    final syncedRaw = data['syncedLyrics'] as String? ?? '';
    final plainRaw = data['plainLyrics'] as String? ?? '';

    final syncedLines =
        syncedRaw.isNotEmpty ? LrcParser.parse(syncedRaw) : const <LyricLine>[];

    return LyricsResult(
      syncedLines: syncedLines,
      plainLyrics: plainRaw,
    );
  }
}

final lyricsServiceProvider = Provider<LyricsService>((ref) {
  return LyricsService();
});

final trackLyricsProvider = FutureProvider<LyricsResult>((ref) async {
  final track = ref.watch(currentTrackProvider).valueOrNull;
  if (track == null) return const LyricsResult();
  return ref.watch(lyricsServiceProvider).fetchLyrics(track);
});
