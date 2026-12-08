import 'package:dio/dio.dart';

import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/network/dio_client.dart';
import 'innertube_parsers.dart';

/// Client for YouTube Music InnerTube endpoints (home, search, browse, next).
class InnerTubeService {
  InnerTubeService({Dio? dio}) : _dio = dio ?? DioClient.createInnerTubeDio();

  final Dio _dio;

  Future<List<HomeSection>> fetchHomeFeed() async {
    final sections = <HomeSection>[];

    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/browse',
        data: <String, dynamic>{
          'context': DioClient.innerTubeContext,
          'browseId': 'FEmusic_home',
        },
      );
      final data = response.data;
      if (data != null) {
        sections.addAll(InnerTubeParsers.parseHomeFeed(data));
      }
    } catch (_) {
      // Fall through to explore/charts fallback below.
    }

    if (sections.length < 2) {
      try {
        final exploreResp = await _dio.post<Map<String, dynamic>>(
          '/browse',
          data: <String, dynamic>{
            'context': DioClient.innerTubeContext,
            'browseId': 'FEmusic_explore',
          },
        );
        final exploreData = exploreResp.data;
        if (exploreData != null) {
          sections.addAll(InnerTubeParsers.parseHomeFeed(exploreData));
        }
      } catch (_) {}
    }

    return sections;
  }

  Future<SearchResults> search(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const SearchResults();

    final response = await _dio.post<Map<String, dynamic>>(
      '/search',
      data: <String, dynamic>{
        'context': DioClient.innerTubeContext,
        'query': trimmed,
      },
    );
    final data = response.data;
    if (data == null) return const SearchResults();
    return InnerTubeParsers.parseSearchResults(data);
  }

  Future<List<HomeSection>> fetchExploreFeed() async {
    return fetchBrowseSections('FEmusic_explore');
  }

  Future<List<HomeSection>> fetchBrowseSections(
    String browseId, {
    String? params,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/browse',
        data: <String, dynamic>{
          'context': DioClient.innerTubeContext,
          'browseId': browseId,
          if (params != null && params.isNotEmpty) 'params': params,
        },
      );
      final data = response.data;
      if (data == null) return const [];
      return InnerTubeParsers.parseHomeFeed(data);
    } catch (_) {
      return const [];
    }
  }

  Future<List<Track>> fetchBrowseTracks(
    String browseId, {
    bool isWatchPlaylist = false,
  }) async {
    if (isWatchPlaylist) {
      final nextTracks = await fetchWatchPlaylist(browseId);
      if (nextTracks.isNotEmpty) return nextTracks;
    }

    final normalizedId =
        (!browseId.startsWith('VL') &&
                !browseId.startsWith('MPREb_') &&
                !browseId.startsWith('UC') &&
                !browseId.startsWith('FE') &&
                (browseId.startsWith('PL') ||
                    browseId.startsWith('OLAK') ||
                    browseId.startsWith('RD')))
            ? 'VL$browseId'
            : browseId;

    final response = await _dio.post<Map<String, dynamic>>(
      '/browse',
      data: <String, dynamic>{
        'context': DioClient.innerTubeContext,
        'browseId': normalizedId,
      },
    );
    final data = response.data;
    if (data == null) return const [];
    final tracks = InnerTubeParsers.parseBrowseTracks(data);
    if (tracks.isEmpty && !isWatchPlaylist) {
      final audioPlaylistId =
          InnerTubeParsers.extractBrowseAudioPlaylistId(data) ?? browseId;
      return fetchWatchPlaylist(audioPlaylistId);
    }
    return tracks;
  }

  Future<List<Track>> fetchWatchPlaylist(String playlistId) async {
    try {
      final cleanId =
          playlistId.startsWith('VL') ? playlistId.substring(2) : playlistId;
      final response = await _dio.post<Map<String, dynamic>>(
        '/next',
        data: <String, dynamic>{
          'context': DioClient.innerTubeContext,
          'playlistId': cleanId,
        },
      );
      final data = response.data;
      if (data == null) return const [];
      return InnerTubeParsers.parseUpNextTracks(data);
    } catch (_) {
      return const [];
    }
  }

  Future<List<Track>> fetchUpNext(String videoId) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/next',
      data: <String, dynamic>{
        'context': DioClient.innerTubeContext,
        'videoId': videoId,
      },
    );
    final data = response.data;
    if (data == null) return const [];
    return InnerTubeParsers.parseUpNextTracks(data);
  }

  Future<List<Track>> fetchLikedSongs() {
    return fetchBrowseTracks('VLLM');
  }

  Future<List<BrowseItem>> fetchLibraryPlaylists() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/browse',
      data: <String, dynamic>{
        'context': DioClient.innerTubeContext,
        'browseId': 'FEmusic_liked_playlists',
      },
    );
    final data = response.data;
    if (data == null) return const [];
    return InnerTubeParsers.parseLibraryPlaylists(data);
  }

  Future<({String name, String handle, String avatarUrl})>
      fetchAccountProfile() async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/account/account_menu',
        data: <String, dynamic>{
          'context': DioClient.innerTubeContext,
        },
      );
      final data = response.data;
      if (data == null) return (name: '', handle: '', avatarUrl: '');
      return InnerTubeParsers.parseAccountProfile(data);
    } catch (_) {
      return (name: '', handle: '', avatarUrl: '');
    }
  }

  Future<String> fetchAccountName() async {
    final profile = await fetchAccountProfile();
    return profile.name;
  }

  Future<void> setLikeStatus(String videoId, {required bool like}) async {
    try {
      await _dio.post<Map<String, dynamic>>(
        like ? '/like/like' : '/like/removelike',
        data: <String, dynamic>{
          'context': DioClient.innerTubeContext,
          'target': {'videoId': videoId},
        },
      );
    } catch (_) {}
  }
}
