import 'package:dio/dio.dart';

import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/network/dio_client.dart';
import 'innertube_parsers.dart';

/// Client for YouTube Music InnerTube endpoints (home, search, browse, next).
class InnerTubeService {
  InnerTubeService({
    Dio? dio,
    Map<String, dynamic> Function()? contextBuilder,
  })  : _dio = dio ?? DioClient.createInnerTubeDio(),
        _contextBuilder = contextBuilder;

  final Dio _dio;
  final Map<String, dynamic> Function()? _contextBuilder;

  Map<String, dynamic> get _context =>
      _contextBuilder?.call() ?? DioClient.innerTubeContext;

  Future<List<HomeSection>> fetchHomeFeed() async {
    final sections = <HomeSection>[];
    final seenTitles = <String>{};

    void addUnique(Iterable<HomeSection> incoming) {
      for (final sec in incoming) {
        final key = sec.title.trim().toLowerCase();
        if (key.isEmpty || seenTitles.contains(key)) continue;
        seenTitles.add(key);
        sections.add(sec);
      }
    }

    String? continuation;
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/browse',
        data: <String, dynamic>{
          'context': _context,
          'browseId': 'FEmusic_home',
        },
      );
      final data = response.data;
      if (data != null) {
        addUnique(InnerTubeParsers.parseHomeFeed(data));
        continuation = InnerTubeParsers.extractHomeContinuationToken(data);
      }
    } catch (_) {
      // Fall through to explore/charts fallback below.
    }

    // Load up to 2 continuation pages so Home includes Speed Dial, Mixed for
    // You, Forgotten Favorites, Trending, New Releases, and recommended shelves.
    for (var page = 0; page < 2 && continuation != null; page++) {
      try {
        final contResp = await _dio.post<Map<String, dynamic>>(
          '/browse',
          queryParameters: <String, dynamic>{
            'ctoken': continuation,
            'continuation': continuation,
            'type': 'next',
          },
          data: <String, dynamic>{
            'context': _context,
          },
        );
        final contData = contResp.data;
        if (contData == null) break;
        addUnique(InnerTubeParsers.parseHomeContinuation(contData));
        continuation = InnerTubeParsers.extractHomeContinuationToken(contData);
      } catch (_) {
        break;
      }
    }

    bool hasTrendingTracks() => sections.any((s) {
          final lower = s.title.toLowerCase();
          return s.tracks.isNotEmpty &&
              (lower.contains('trending') ||
                  lower.contains('top songs') ||
                  lower.contains('chart'));
        });

    // Enrich Home with Trending Songs / Charts when not returned by FEmusic_home.
    if (!hasTrendingTracks()) {
      try {
        final chartsResp = await _dio.post<Map<String, dynamic>>(
          '/browse',
          data: <String, dynamic>{
            'context': _context,
            'browseId': 'FEmusic_charts',
          },
        );
        final chartsData = chartsResp.data;
        if (chartsData != null) {
          final chartSections = InnerTubeParsers.parseHomeFeed(chartsData);
          final trendingSec = chartSections.cast<HomeSection?>().firstWhere(
                (s) => s != null && s.tracks.isNotEmpty,
                orElse: () => null,
              );
          if (trendingSec != null) {
            addUnique([
              HomeSection(
                title: 'Trending songs',
                subtitle: 'POPULAR RIGHT NOW',
                tracks: trendingSec.tracks.take(20).toList(),
              ),
            ]);
          }
        }
      } catch (_) {}
    }

    if (sections.length < 3 || !hasTrendingTracks()) {
      try {
        final exploreResp = await _dio.post<Map<String, dynamic>>(
          '/browse',
          data: <String, dynamic>{
            'context': _context,
            'browseId': 'FEmusic_explore',
          },
        );
        final exploreData = exploreResp.data;
        if (exploreData != null) {
          addUnique(InnerTubeParsers.parseHomeFeed(exploreData));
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
        'context': _context,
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
          'context': _context,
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
        'context': _context,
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
          'context': _context,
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
        'context': _context,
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
        'context': _context,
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
          'context': _context,
          'deviceTheme': 'DEVICE_THEME_SUPPORTED',
          'userInterfaceTheme': 'USER_INTERFACE_THEME_DARK',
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
          'context': _context,
          'target': {'videoId': videoId},
        },
      );
    } catch (_) {}
  }
}
