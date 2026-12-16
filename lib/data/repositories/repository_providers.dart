import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/network/dio_client.dart';
import '../../player/player_providers.dart';
import '../innertube/innertube_service.dart';
import '../innertube/stream_resolver.dart';
import '../innertube/webview_js_bridge.dart';
import '../innertube/ytm_auth_service.dart';
import '../local/settings_service.dart';
import 'library_repository.dart';
import 'music_repository.dart';

final innerTubeServiceProvider = Provider<InnerTubeService>((ref) {
  final authNotifier = ref.read(ytmAuthProvider.notifier);
  return InnerTubeService(
    dio: DioClient.createInnerTubeDio(
      authHeadersBuilder: authNotifier.buildAuthHeaders,
      visitorDataGetter: () => ref.read(settingsProvider).visitorData,
      onVisitorData: (visitor) {
        ref.read(settingsProvider.notifier).setVisitorData(visitor);
      },
    ),
    contextBuilder: () {
      final settings = ref.read(settingsProvider);
      return DioClient.buildInnerTubeContext(
        hl: settings.contentLanguage,
        gl: settings.effectiveContentRegion,
        visitorData: settings.visitorData,
      );
    },
  );
});

final streamResolverProvider = Provider<StreamResolver>((ref) {
  final resolver = StreamResolver(
    cookieBuilder: () => ref.read(ytmAuthProvider).cookie,
    bridge: ref.watch(webViewJsBridgeProvider),
  );
  ref.listen<String>(
    ytmAuthProvider.select((s) => s.cookie),
    (_, _) => resolver.onSessionChanged(),
  );
  ref.onDispose(resolver.dispose);
  return resolver;
});

final playbackErrorProvider = StateProvider<String?>((ref) => null);
final resolvingTrackProvider = StateProvider<Track?>((ref) => null);

final musicRepositoryProvider = Provider<MusicRepository>((ref) {
  return MusicRepository(
    innerTube: ref.watch(innerTubeServiceProvider),
    streamResolver: ref.watch(streamResolverProvider),
    database: ref.watch(databaseProvider),
  );
});

final libraryRepositoryProvider = Provider<LibraryRepository>((ref) {
  return LibraryRepository(
    database: ref.watch(databaseProvider),
    streamResolver: ref.watch(streamResolverProvider),
  );
});

final selectedMoodProvider = StateProvider<String>((ref) => 'All');

final homeFeedProvider = FutureProvider<List<HomeSection>>((ref) async {
  // Re-fetch personalized home feed whenever auth, region, or language changes.
  ref.watch(ytmAuthProvider.select((s) => s.cookie));
  ref.watch(settingsProvider.select((s) => s.contentRegion));
  ref.watch(settingsProvider.select((s) => s.contentLanguage));
  final mood = ref.watch(selectedMoodProvider);
  final repo = ref.watch(musicRepositoryProvider);
  if (mood == 'All') {
    return repo.getHomeFeed();
  }
  final results = await repo.search('$mood music mix');
  return [
    if (results.songs.isNotEmpty)
      HomeSection(
        title: '$mood Quick Picks',
        subtitle: 'CURATED FOR YOUR MOOD',
        tracks: results.songs,
      ),
    if (results.playlists.isNotEmpty || results.albums.isNotEmpty)
      HomeSection(
        title: '$mood Mixes & Albums',
        items: [...results.playlists, ...results.albums],
      ),
  ];
});

final exploreFilterProvider = StateProvider<String?>((ref) => null);

final exploreFeedProvider = FutureProvider<List<HomeSection>>((ref) async {
  ref.watch(settingsProvider.select((s) => s.contentRegion));
  ref.watch(settingsProvider.select((s) => s.contentLanguage));
  final filter = ref.watch(exploreFilterProvider);
  final repo = ref.watch(musicRepositoryProvider);
  if (filter == 'new_releases') {
    final sections = await repo.getBrowseSections('FEmusic_new_releases');
    if (sections.isNotEmpty) return sections;
  } else if (filter == 'charts') {
    final sections = await repo.getBrowseSections('FEmusic_charts');
    if (sections.isNotEmpty) return sections;
  }
  return repo.getExploreFeed();
});

final searchQueryProvider = StateProvider<String>((ref) => '');

final searchResultsProvider = FutureProvider<SearchResults>((ref) async {
  final query = ref.watch(searchQueryProvider).trim();
  if (query.isEmpty) return const SearchResults();
  return ref.watch(musicRepositoryProvider).search(query);
});

final likedTracksProvider = StreamProvider<List<Track>>((ref) {
  return ref.watch(libraryRepositoryProvider).watchLikedTracks();
});

final downloadedTracksProvider = StreamProvider<List<Track>>((ref) {
  return ref.watch(libraryRepositoryProvider).watchDownloadedTracks();
});

final localTracksProvider = StreamProvider<List<Track>>((ref) {
  return ref.watch(libraryRepositoryProvider).watchLocalTracks();
});

final playHistoryProvider = StreamProvider<List<Track>>((ref) {
  return ref.watch(libraryRepositoryProvider).watchHistory();
});

final playlistsProvider = StreamProvider<List<PlaylistModel>>((ref) {
  return ref.watch(libraryRepositoryProvider).watchPlaylists();
});

final playlistTracksProvider =
    StreamProvider.family<List<Track>, String>((ref, playlistId) {
  return ref.watch(libraryRepositoryProvider).watchPlaylistTracks(playlistId);
});

/// Coordinates YouTube Music account library syncing into local Drift DB.
final ytmSyncControllerProvider = Provider<YtmSyncController>((ref) {
  return YtmSyncController(ref);
});

class YtmSyncController {
  YtmSyncController(this._ref);
  final Ref _ref;

  Future<void> refreshAccountProfile() async {
    final auth = _ref.read(ytmAuthProvider);
    if (!auth.isSignedIn) return;
    final profile = await _ref.read(innerTubeServiceProvider).fetchAccountProfile();
    if (profile.name.isNotEmpty ||
        profile.handle.isNotEmpty ||
        profile.avatarUrl.isNotEmpty) {
      await _ref.read(ytmAuthProvider.notifier).setAccountProfile(
            name: profile.name,
            handle: profile.handle,
            avatarUrl: profile.avatarUrl,
          );
    }
  }

  Future<({int likedCount, int playlistCount})> syncLibrary() async {
    final auth = _ref.read(ytmAuthProvider);
    if (!auth.isSignedIn) {
      return (likedCount: 0, playlistCount: 0);
    }

    final authNotifier = _ref.read(ytmAuthProvider.notifier);
    final innerTube = _ref.read(innerTubeServiceProvider);
    final db = _ref.read(databaseProvider);

    authNotifier.setSyncing(true);
    try {
      final profile = await innerTube.fetchAccountProfile();
      if (profile.name.isNotEmpty ||
          profile.handle.isNotEmpty ||
          profile.avatarUrl.isNotEmpty) {
        await authNotifier.setAccountProfile(
          name: profile.name,
          handle: profile.handle,
          avatarUrl: profile.avatarUrl,
        );
      }

      final likedSongs = await innerTube.fetchLikedSongs();
      for (final track in likedSongs) {
        await db.setLiked(track, true);
      }

      final playlists = await innerTube.fetchLibraryPlaylists();
      var syncedPlaylists = 0;
      for (final pl in playlists) {
        if (pl.id == 'VLLM' || pl.id == 'LM') continue;
        final tracks = await innerTube.fetchBrowseTracks(pl.id);
        await db.upsertPlaylistWithTracks(
          id: 'ytm_${pl.id}',
          name: pl.title,
          description: pl.subtitle,
          artworkUrl: pl.artworkUrl,
          tracks: tracks,
        );
        syncedPlaylists++;
      }

      _ref.invalidate(homeFeedProvider);
      return (likedCount: likedSongs.length, playlistCount: syncedPlaylists);
    } finally {
      authNotifier.setSyncing(false);
    }
  }
}

/// Helper provider exposing playback actions wired to stream resolution & history.
final playbackControllerProvider = Provider<PlaybackController>((ref) {
  return PlaybackController(ref);
});

class PlaybackController {
  PlaybackController(this._ref);
  final Ref _ref;

  Future<void> playQueue(List<Track> tracks, {int initialIndex = 0}) async {
    if (tracks.isEmpty) return;
    _ref.read(playbackErrorProvider.notifier).state = null;

    final handler = _ref.read(audioHandlerProvider);
    final musicRepo = _ref.read(musicRepositoryProvider);
    final libraryRepo = _ref.read(libraryRepositoryProvider);
    final resolver = _ref.read(streamResolverProvider);

    handler.onResolveStream = (track) {
      final s = _ref.read(settingsProvider);
      return musicRepo.resolvePlayableTrack(
        track,
        preferOpus: s.preferOpusHighQuality,
        maxBitrateKbps: s.streamQuality.maxBitrateKbps,
      );
    };
    handler.onFetchRadioTracks = (seed) {
      if (!_ref.read(settingsProvider).autoPlayRadio) {
        return Future.value(const []);
      }
      return musicRepo.getUpNext(seed.id);
    };
    handler.onTrackStarted = (track) => libraryRepo.recordPlayHistory(track);
    handler.onTrackResolving = (track) {
      _ref.read(resolvingTrackProvider.notifier).state = track;
    };
    handler.onRecoverStream = (track) async {
      final s = _ref.read(settingsProvider);
      final recovered = await musicRepo.resolvePlayableTrack(
        track,
        preferOpus: s.preferOpusHighQuality,
        maxBitrateKbps: s.streamQuality.maxBitrateKbps,
        forceRefresh: true,
      );
      if (recovered == null && resolver.lastError != null) {
        _ref.read(playbackErrorProvider.notifier).state = resolver.lastError;
      }
      return recovered;
    };

    final safeIdx = initialIndex.clamp(0, tracks.length - 1);
    final target = tracks[safeIdx];
    _ref.read(resolvingTrackProvider.notifier).state = target;

    try {
      final s = _ref.read(settingsProvider);
      final resolvedTarget = await musicRepo.resolvePlayableTrack(
        target,
        preferOpus: s.preferOpusHighQuality,
        maxBitrateKbps: s.streamQuality.maxBitrateKbps,
      );

      if (resolvedTarget == null) {
        _ref.read(playbackErrorProvider.notifier).state =
            resolver.lastError ?? 'Unable to play "${target.title}".';
        return;
      }

      final updatedTracks = List<Track>.from(tracks);
      updatedTracks[safeIdx] = resolvedTarget;
      unawaited(libraryRepo.recordPlayHistory(resolvedTarget));

      await handler.setQueueAndPlay(updatedTracks, initialIndex: safeIdx);
      final resolving = _ref.read(resolvingTrackProvider);
      if (resolving?.id == target.id) {
        _ref.read(resolvingTrackProvider.notifier).state = null;
      }
    } catch (e, st) {
      resolver.invalidate(target.id);
      debugPrint('PlaybackController error for "${target.title}": $e\n$st');
      _ref.read(playbackErrorProvider.notifier).state =
          'Playback failed: $e';
    } finally {
      final resolving = _ref.read(resolvingTrackProvider);
      if (resolving?.id == target.id) {
        _ref.read(resolvingTrackProvider.notifier).state = null;
      }
    }
  }

  Future<void> playSingle(Track track) async {
    await playQueue([track], initialIndex: 0);
  }
}
