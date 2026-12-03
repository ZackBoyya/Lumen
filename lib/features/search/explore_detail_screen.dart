import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/glass_widgets.dart';
import '../../data/repositories/repository_providers.dart';

final exploreDetailSectionsProvider = FutureProvider.family<List<HomeSection>,
    ({String browseId, String? params})>((ref, query) {
  return ref
      .watch(musicRepositoryProvider)
      .getBrowseSections(query.browseId, params: query.params);
});

/// Dedicated page for Explore sub-destinations (e.g. New releases, Charts).
class ExploreDetailScreen extends ConsumerWidget {
  const ExploreDetailScreen({
    super.key,
    required this.title,
    required this.browseId,
    this.browseParams,
  });

  final String title;
  final String browseId;
  final String? browseParams;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = (browseId: browseId, params: browseParams);
    final sectionsAsync = ref.watch(exploreDetailSectionsProvider(query));

    return Scaffold(
      backgroundColor: LumenColors.obsidian,
      appBar: AppBar(
        backgroundColor: LumenColors.obsidian,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          title,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
          ),
        ),
      ),
      body: RefreshIndicator(
        color: LumenColors.accent,
        backgroundColor: LumenColors.surface,
        onRefresh: () =>
            ref.refresh(exploreDetailSectionsProvider(query).future),
        child: sectionsAsync.when(
          loading: () => const Center(
            child: CircularProgressIndicator(color: LumenColors.accent),
          ),
          error: (_, _) => Center(
            child: ElevatedButton(
              onPressed: () =>
                  ref.invalidate(exploreDetailSectionsProvider(query)),
              style: ElevatedButton.styleFrom(
                backgroundColor: LumenColors.accent,
                foregroundColor: Colors.white,
              ),
              child: const Text('Retry'),
            ),
          ),
          data: (sections) {
            if (sections.isEmpty) {
              return const Center(
                child: Text(
                  'No items available right now.',
                  style: TextStyle(color: LumenColors.textSecondary),
                ),
              );
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 140),
              children: [
                for (final section in sections) ...[
                  Text(
                    section.title,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (section.items.isNotEmpty &&
                      (section.items.first.type == BrowseItemType.artist ||
                          section.title.toLowerCase().contains('artist')))
                    _TopArtistsShelf(artists: section.items)
                  else if (section.items.isNotEmpty)
                    _DetailBrowseCarousel(items: section.items)
                  else if (section.tracks.isNotEmpty &&
                      (browseId == 'FEmusic_charts' ||
                          section.title.toLowerCase().contains('top') ||
                          section.title.toLowerCase().contains('trending')))
                    _DetailTrackList(tracks: section.tracks)
                  else if (section.tracks.isNotEmpty)
                    _DetailTrackCarousel(
                      tracks: section.tracks,
                      isVideo: section.title.toLowerCase().contains('video'),
                    ),
                  const SizedBox(height: 26),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TopArtistsShelf extends ConsumerWidget {
  const _TopArtistsShelf({required this.artists});
  final List<BrowseItem> artists;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pageCount = (artists.length / 4).ceil();
    return SizedBox(
      height: 268,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: pageCount,
        separatorBuilder: (_, _) => const SizedBox(width: 16),
        itemBuilder: (context, pageIdx) {
          final start = pageIdx * 4;
          final end = (start + 4).clamp(0, artists.length);
          final columnItems = artists.sublist(start, end);

          return SizedBox(
            width: MediaQuery.of(context).size.width - 72,
            child: Column(
              children: [
                for (var i = 0; i < columnItems.length; i++)
                  _TopArtistRow(
                    rank: start + i + 1,
                    artist: columnItems[i],
                    onTap: () async {
                      final item = columnItems[i];
                      showLumenToast(context, 'Loading ${item.title}...');
                      var tracks = await ref
                          .read(musicRepositoryProvider)
                          .getBrowseTracks(item.id);
                      if (tracks.isEmpty) {
                        final res = await ref
                            .read(musicRepositoryProvider)
                            .search(item.title);
                        tracks = res.songs;
                      }
                      if (tracks.isNotEmpty) {
                        await ref
                            .read(playbackControllerProvider)
                            .playQueue(tracks);
                      } else if (context.mounted) {
                        showLumenToast(
                            context, 'No tracks found for ${item.title}');
                      }
                    },
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _TopArtistRow extends StatelessWidget {
  const _TopArtistRow({
    required this.rank,
    required this.artist,
    required this.onTap,
  });

  final int rank;
  final BrowseItem artist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            TrackArtwork(
              artworkUrl: artist.artworkUrl,
              size: 48,
              borderRadius: 24,
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 24,
              child: Text(
                '$rank',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: LumenColors.textSecondary,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    artist.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  if (artist.subtitle.isNotEmpty)
                    Text(
                      artist.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: LumenColors.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailBrowseCarousel extends ConsumerWidget {
  const _DetailBrowseCarousel({required this.items});
  final List<BrowseItem> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SizedBox(
      height: 206,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, index) {
          final item = items[index];
          return GestureDetector(
            onTap: () async {
              showLumenToast(context, 'Loading ${item.title}...');
              final tracks = await ref
                  .read(musicRepositoryProvider)
                  .getBrowseTracks(item.id);
              if (tracks.isNotEmpty) {
                await ref.read(playbackControllerProvider).playQueue(tracks);
              } else if (context.mounted) {
                showLumenToast(context, 'No tracks found in ${item.title}');
              }
            },
            child: SizedBox(
              width: 152,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TrackArtwork(
                    artworkUrl: item.artworkUrl,
                    size: 152,
                    borderRadius: 14,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    item.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: LumenColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DetailTrackCarousel extends ConsumerWidget {
  const _DetailTrackCarousel({
    required this.tracks,
    this.isVideo = false,
  });

  final List<Track> tracks;
  final bool isVideo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cardWidth = isVideo ? 220.0 : 152.0;
    final cardHeight = isVideo ? 124.0 : 152.0;

    return SizedBox(
      height: cardHeight + 54,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: tracks.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, index) {
          final track = tracks[index];
          return GestureDetector(
            onTap: () => ref
                .read(playbackControllerProvider)
                .playQueue(tracks, initialIndex: index),
            child: SizedBox(
              width: cardWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: SizedBox(
                          width: cardWidth,
                          height: cardHeight,
                          child: TrackArtwork(
                            artworkUrl: track.artworkUrl,
                            borderRadius: 14,
                          ),
                        ),
                      ),
                      if (isVideo)
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.6),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 26,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: LumenColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DetailTrackList extends ConsumerWidget {
  const _DetailTrackList({required this.tracks});
  final List<Track> tracks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      children: [
        for (var i = 0; i < tracks.length; i++)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 2),
            leading: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 24,
                  child: Text(
                    '${i + 1}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: LumenColors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TrackArtwork(
                  artworkUrl: tracks[i].artworkUrl,
                  size: 48,
                  borderRadius: 8,
                ),
              ],
            ),
            title: Text(
              tracks[i].title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
            subtitle: Text(
              tracks[i].artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                color: LumenColors.textSecondary,
              ),
            ),
            onTap: () => ref
                .read(playbackControllerProvider)
                .playQueue(tracks, initialIndex: i),
          ),
      ],
    );
  }
}
