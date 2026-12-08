import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen/core/models/playlist.dart';
import 'package:lumen/core/models/track.dart';
import 'package:lumen/core/theme/app_theme.dart';
import 'package:lumen/core/widgets/glass_widgets.dart';
import 'package:lumen/data/repositories/repository_providers.dart';
import 'package:lumen/player/player_providers.dart';

typedef CollectionQuery = ({
  String id,
  String title,
  bool isWatchPlaylist,
  bool isArtist,
});

final collectionTracksProvider =
    FutureProvider.family<List<Track>, CollectionQuery>((ref, query) async {
      final repo = ref.watch(musicRepositoryProvider);
      var tracks = await repo.getBrowseTracks(
        query.id,
        isWatchPlaylist: query.isWatchPlaylist,
      );
      if (tracks.isEmpty && query.isArtist && query.title.isNotEmpty) {
        final res = await repo.search(query.title);
        tracks = res.songs;
      }
      return tracks;
    });

/// Detail view for an album, playlist, or artist collection.
class CollectionScreen extends ConsumerWidget {
  const CollectionScreen({required this.item, super.key});

  final BrowseItem item;

  String get _typeLabel => switch (item.type) {
    BrowseItemType.album => 'Album',
    BrowseItemType.artist => 'Artist',
    BrowseItemType.playlist => 'Playlist',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = (
      id: item.id,
      title: item.title,
      isWatchPlaylist: item.isWatchPlaylist,
      isArtist: item.type == BrowseItemType.artist,
    );
    final tracksAsync = ref.watch(collectionTracksProvider(query));
    final accent = item.accentColorValue != null
        ? Color(item.accentColorValue!)
        : LumenColors.accent;

    return Scaffold(
      backgroundColor: LumenColors.obsidian,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: LumenColors.obsidian.withValues(alpha: 0.92),
            surfaceTintColor: Colors.transparent,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded),
              color: LumenColors.textPrimary,
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: Text(
              _typeLabel,
              style: const TextStyle(
                color: LumenColors.textSecondary,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            centerTitle: true,
          ),
          SliverToBoxAdapter(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    accent.withValues(alpha: 0.22),
                    LumenColors.obsidian,
                  ],
                ),
              ),
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
              child: Column(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.28),
                          blurRadius: 32,
                          offset: const Offset(0, 14),
                        ),
                      ],
                    ),
                    child: TrackArtwork(
                      artworkUrl: item.artworkUrl,
                      size: 204,
                      borderRadius: item.type == BrowseItemType.artist
                          ? 102
                          : 20,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    item.title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: LumenColors.textPrimary,
                      fontSize: 23,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                    ),
                  ),
                  if (item.subtitle.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      item.subtitle,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: LumenColors.textSecondary,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  tracksAsync.when(
                    data: (tracks) {
                      final isPlaying = ref.watch(isPlayingProvider).valueOrNull ?? false;
                      final currentId = ref.watch(currentTrackProvider).valueOrNull?.id;
                      final resolving = ref.watch(resolvingTrackProvider);
                      final isResolvingFromList = resolving != null &&
                          !(isPlaying && currentId == resolving.id) &&
                          tracks.any((t) => t.id == resolving.id);
                      return _ActionButtonsRow(
                        tracks: tracks,
                        isLoading: isResolvingFromList,
                        onPlayAll: tracks.isEmpty
                            ? null
                            : () => ref
                                .read(playbackControllerProvider)
                                .playQueue(tracks),
                        onShuffle: tracks.isEmpty
                            ? null
                            : () {
                                final shuffled = List<Track>.of(tracks)
                                  ..shuffle();
                                ref
                                    .read(playbackControllerProvider)
                                    .playQueue(shuffled);
                              },
                      );
                    },
                    loading: () => const SizedBox(height: 46),
                    error: (error, stack) => const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
          tracksAsync.when(
            loading: () => const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: CircularProgressIndicator(color: LumenColors.accent),
              ),
            ),
            error: (error, stack) => SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.wifi_off_rounded,
                      size: 44,
                      color: LumenColors.textMuted,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Could not load tracks for this collection',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: LumenColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      error.toString(),
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: LumenColors.textMuted,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: LumenColors.accent,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () =>
                          ref.invalidate(collectionTracksProvider(query)),
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
            data: (tracks) {
              if (tracks.isEmpty) {
                return SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.library_music_outlined,
                          size: 44,
                          color: LumenColors.textMuted,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'No playable tracks found',
                          style: TextStyle(
                            color: LumenColors.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 14),
                        OutlinedButton.icon(
                          onPressed: () =>
                              ref.invalidate(collectionTracksProvider(query)),
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Reload'),
                        ),
                      ],
                    ),
                  ),
                );
              }

              return SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 110),
                sliver: SliverList.separated(
                  itemCount: tracks.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 1,
                    indent: 54,
                    color: Colors.white.withValues(alpha: 0.06),
                  ),
                  itemBuilder: (context, index) {
                    final track = tracks[index];
                    return _CollectionTrackTile(
                      index: index + 1,
                      track: track,
                      onTap: () => ref
                          .read(playbackControllerProvider)
                          .playQueue(tracks, initialIndex: index),
                    );
                  },
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ActionButtonsRow extends StatelessWidget {
  const _ActionButtonsRow({
    required this.tracks,
    required this.onPlayAll,
    required this.onShuffle,
    this.isLoading = false,
  });

  final List<Track> tracks;
  final VoidCallback? onPlayAll;
  final VoidCallback? onShuffle;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: LumenColors.accent,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: onPlayAll,
            icon: isLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2.2,
                    ),
                  )
                : const Icon(Icons.play_arrow_rounded, size: 22),
            label: Text(
              isLoading ? 'Loading...' : 'Play',
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: GlassContainer(
            borderRadius: BorderRadius.circular(14),
            padding: EdgeInsets.zero,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onShuffle,
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 13),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.shuffle_rounded,
                      size: 20,
                      color: LumenColors.textPrimary,
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Shuffle',
                      style: TextStyle(
                        color: LumenColors.textPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CollectionTrackTile extends ConsumerWidget {
  const _CollectionTrackTile({
    required this.index,
    required this.track,
    required this.onTap,
  });

  final int index;
  final Track track;
  final VoidCallback onTap;

  String _formatDuration(Duration d) {
    if (d <= Duration.zero) return '';
    final totalSeconds = d.inSeconds;
    final mins = totalSeconds ~/ 60;
    final secs = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final durationLabel = _formatDuration(track.duration);
    final subtitle = [
      if (track.artist.isNotEmpty) track.artist,
      if (durationLabel.isNotEmpty) durationLabel,
    ].join(' • ');

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          children: [
            SizedBox(
              width: 34,
              child: Text(
                '$index',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: LumenColors.textMuted,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: LumenColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: LumenColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(
                Icons.more_vert_rounded,
                color: LumenColors.textMuted,
                size: 20,
              ),
              color: LumenColors.modalSurface,
              onSelected: (value) async {
                switch (value) {
                  case 'queue':
                    await ref.read(audioHandlerProvider).appendToQueue(track);
                    if (context.mounted) {
                      showLumenToast(
                        context,
                        'Added "${track.title}" to queue',
                      );
                    }
                  case 'like':
                    final liked = await ref
                        .read(libraryRepositoryProvider)
                        .toggleLike(track);
                    if (context.mounted) {
                      showLumenToast(
                        context,
                        liked ? 'Added to Liked Songs' : 'Removed from Liked',
                      );
                    }
                  case 'download':
                    if (context.mounted) {
                      showLumenToast(context, 'Downloading "${track.title}"…');
                    }
                    try {
                      await ref
                          .read(libraryRepositoryProvider)
                          .downloadTrack(track);
                      if (context.mounted) {
                        showLumenToast(
                          context,
                          'Downloaded "${track.title}"',
                        );
                      }
                    } catch (e) {
                      if (context.mounted) {
                        showLumenToast(context, 'Download failed: $e');
                      }
                    }
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: 'queue',
                  child: Row(
                    children: [
                      Icon(Icons.queue_music_rounded, size: 18),
                      SizedBox(width: 10),
                      Text('Add to Queue'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'like',
                  child: Row(
                    children: [
                      Icon(Icons.favorite_border_rounded, size: 18),
                      SizedBox(width: 10),
                      Text('Toggle Like'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'download',
                  child: Row(
                    children: [
                      Icon(Icons.download_rounded, size: 18),
                      SizedBox(width: 10),
                      Text('Download Offline'),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
