import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../innertube/innertube_service.dart';
import '../innertube/stream_resolver.dart';
import '../local/database.dart';

/// Unified repository for YouTube Music discovery, search, and stream resolution.
class MusicRepository {
  MusicRepository({
    required this._innerTube,
    required this._streamResolver,
    required this._database,
  });

  final InnerTubeService _innerTube;
  final StreamResolver _streamResolver;
  final AppDatabase _database;

  Future<List<HomeSection>> getHomeFeed() => _innerTube.fetchHomeFeed();

  Future<List<HomeSection>> getExploreFeed() => _innerTube.fetchExploreFeed();

  Future<List<HomeSection>> getBrowseSections(
    String browseId, {
    String? params,
  }) =>
      _innerTube.fetchBrowseSections(browseId, params: params);

  Future<SearchResults> search(String query) => _innerTube.search(query);

  Future<List<Track>> getBrowseTracks(
    String browseId, {
    bool isWatchPlaylist = false,
  }) =>
      _innerTube.fetchBrowseTracks(
        browseId,
        isWatchPlaylist: isWatchPlaylist,
      );

  Future<List<Track>> getUpNext(String videoId) =>
      _innerTube.fetchUpNext(videoId);

  Future<Track?> resolvePlayableTrack(
    Track track, {
    bool preferOpus = true,
    int? maxBitrateKbps,
    bool forceRefresh = false,
  }) async {
    final stored = await _database.getTrackById(track.id);
    if (stored != null && stored.isDownloaded && stored.localPath != null) {
      return stored.copyWith(isLiked: stored.isLiked);
    }

    final resolved = await _streamResolver.resolveTrackStream(
      track,
      preferOpus: preferOpus,
      maxBitrateKbps: maxBitrateKbps,
      forceRefresh: forceRefresh,
    );
    if (resolved == null) return null;

    if (stored != null) {
      return resolved.copyWith(isLiked: stored.isLiked);
    }
    return resolved;
  }
}
