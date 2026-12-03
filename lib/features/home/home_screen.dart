import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/glass_widgets.dart';
import '../../data/innertube/ytm_auth_service.dart';
import '../../data/repositories/repository_providers.dart';
import '../../player/player_providers.dart';
import '../auth/ytm_login_sheet.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  static const _moods = ['All', 'Energize', 'Relax', 'Focus', 'Workout', 'Chill'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final homeAsync = ref.watch(homeFeedProvider);
    final historyAsync = ref.watch(playHistoryProvider);
    final selectedMood = ref.watch(selectedMoodProvider);

    return RefreshIndicator(
      color: LumenColors.accent,
      backgroundColor: LumenColors.surface,
      onRefresh: () => ref.refresh(homeFeedProvider.future),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 175),
        children: [
          _buildHeader(context, ref),
          const SizedBox(height: 16),
          _buildMoodChips(ref, selectedMood),
          const SizedBox(height: 22),
          homeAsync.when(
            loading: () => _buildLoadingState(),
            error: (err, _) => _buildErrorState(ref),
            data: (sections) {
              if (sections.isEmpty) {
                return _buildErrorState(ref);
              }
              return _buildFeedContent(context, ref, sections, historyAsync);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(ytmAuthProvider);
    final initial = auth.isSignedIn && auth.accountName.isNotEmpty
        ? auth.accountName.characters.first.toUpperCase()
        : 'L';

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'LUMEN HI-RES',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
                color: LumenColors.accent,
              ),
            ),
            SizedBox(height: 2),
            Text(
              'Listen Now',
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.6,
                color: Colors.white,
              ),
            ),
          ],
        ),
        GestureDetector(
          onTap: () => YtmLoginSheet.show(context),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LumenColors.lumenGradient,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.25),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: LumenColors.accent.withValues(alpha: 0.35),
                      blurRadius: 12,
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Text(
                  initial,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              if (auth.isSignedIn)
                Positioned(
                  right: -1,
                  bottom: -1,
                  child: Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      color: LumenColors.emerald,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: LumenColors.obsidian,
                        width: 2,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMoodChips(WidgetRef ref, String selectedMood) {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _moods.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final mood = _moods[index];
          final active = mood == selectedMood;
          return GestureDetector(
            onTap: () => ref.read(selectedMoodProvider.notifier).state = mood,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
              decoration: BoxDecoration(
                color: active
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: active
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.08),
                ),
              ),
              child: Text(
                mood,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: active ? Colors.black : Colors.white.withValues(alpha: 0.9),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFeedContent(
    BuildContext context,
    WidgetRef ref,
    List<HomeSection> sections,
    AsyncValue<List<Track>> historyAsync,
  ) {
    final history = historyAsync.valueOrNull ?? const <Track>[];
    final widgets = <Widget>[];

    for (var sIdx = 0; sIdx < sections.length; sIdx++) {
      final section = sections[sIdx];

      // Section Header
      widgets.add(_SectionHeader(
        title: section.title,
        subtitle: section.subtitle,
        actionLabel: section.tracks.isNotEmpty ? 'Play All' : null,
        onAction: section.tracks.isNotEmpty
            ? () => ref
                .read(playbackControllerProvider)
                .playQueue(section.tracks)
            : null,
      ));
      widgets.add(const SizedBox(height: 12));

      if (section.items.isNotEmpty) {
        // Horizontal Carousel of Mixes / Playlists / Albums
        widgets.add(_BrowseItemCarousel(items: section.items));
        widgets.add(const SizedBox(height: 26));
      } else if (section.tracks.length >= 6 && sIdx <= 1) {
        // 4-Row Horizontal Paged Song Mixes Shelf (YT Music style)
        widgets.add(_FourRowSongShelf(tracks: section.tracks));
        widgets.add(const SizedBox(height: 26));
      } else if (section.tracks.isNotEmpty) {
        // Horizontal Song Carousel
        widgets.add(_TrackCarousel(tracks: section.tracks));
        widgets.add(const SizedBox(height: 26));
      }

      // Insert Recently Played grid after the first section
      if (sIdx == 0 && history.isNotEmpty) {
        widgets.add(const _SectionHeader(title: 'Recently Played'));
        widgets.add(const SizedBox(height: 12));
        widgets.add(_RecentlyPlayedGrid(history: history));
        widgets.add(const SizedBox(height: 26));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: widgets,
    );
  }

  Widget _buildLoadingState() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 140,
          height: 20,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(6),
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 176,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: 4,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (_, _) => Container(
              width: 156,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
        ),
        const SizedBox(height: 28),
        for (var i = 0; i < 4; i++)
          Container(
            height: 60,
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(14),
            ),
          ),
      ],
    );
  }

  Widget _buildErrorState(WidgetRef ref) {
    return GlassContainer(
      borderRadius: BorderRadius.circular(20),
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          const Icon(Icons.wifi_off_rounded,
              size: 36, color: LumenColors.textSecondary),
          const SizedBox(height: 12),
          const Text(
            'Unable to reach YouTube Music',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            'Check your internet connection or switch to Search / Library.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: Colors.white.withValues(alpha: 0.65),
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: () => ref.invalidate(homeFeedProvider),
            style: ElevatedButton.styleFrom(
              backgroundColor: LumenColors.accent,
              foregroundColor: Colors.white,
              shape: const StadiumBorder(),
            ),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    this.subtitle = '',
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (subtitle.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    subtitle.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.9,
                      color: LumenColors.textSecondary,
                    ),
                  ),
                ),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
        if (actionLabel != null && onAction != null)
          GestureDetector(
            onTap: onAction,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
              ),
              child: Text(
                actionLabel!,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _BrowseItemCarousel extends ConsumerWidget {
  const _BrowseItemCarousel({required this.items});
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
                  Stack(
                    children: [
                      TrackArtwork(
                        artworkUrl: item.artworkUrl,
                        size: 152,
                        borderRadius:
                            item.type == BrowseItemType.artist ? 76 : 16,
                      ),
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.65),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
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

class _TrackCarousel extends ConsumerWidget {
  const _TrackCarousel({required this.tracks});
  final List<Track> tracks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SizedBox(
      height: 198,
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
              width: 144,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TrackArtwork(
                    artworkUrl: track.artworkUrl,
                    size: 144,
                    borderRadius: 16,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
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

/// 4-row horizontal paged shelf matching YouTube Music's "Quick picks / Song mixes".
class _FourRowSongShelf extends ConsumerWidget {
  const _FourRowSongShelf({required this.tracks});
  final List<Track> tracks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pageCount = (tracks.length / 4).ceil();
    return SizedBox(
      height: 268,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: pageCount,
        separatorBuilder: (_, _) => const SizedBox(width: 16),
        itemBuilder: (context, pageIdx) {
          final start = pageIdx * 4;
          final end = (start + 4).clamp(0, tracks.length);
          final columnTracks = tracks.sublist(start, end);

          return SizedBox(
            width: MediaQuery.of(context).size.width - 72,
            child: Column(
              children: [
                for (var i = 0; i < columnTracks.length; i++)
                  _SongMixRow(
                    track: columnTracks[i],
                    onTap: () => ref
                        .read(playbackControllerProvider)
                        .playQueue(tracks, initialIndex: start + i),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SongMixRow extends ConsumerWidget {
  const _SongMixRow({required this.track, required this.onTap});
  final Track track;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            TrackArtwork(
              artworkUrl: track.artworkUrl,
              size: 50,
              borderRadius: 10,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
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
            PopupMenuButton<String>(
              icon: const Icon(
                Icons.more_vert_rounded,
                size: 20,
                color: LumenColors.textSecondary,
              ),
              color: LumenColors.modalSurface,
              onSelected: (value) async {
                if (value == 'queue') {
                  final resolved = await ref
                          .read(musicRepositoryProvider)
                          .resolvePlayableTrack(track) ??
                      track;
                  await ref.read(audioHandlerProvider).appendToQueue(resolved);
                  if (context.mounted) {
                    showLumenToast(context, 'Added to Up Next');
                  }
                } else if (value == 'like') {
                  final liked = await ref
                      .read(libraryRepositoryProvider)
                      .toggleLike(track);
                  if (context.mounted) {
                    showLumenToast(
                      context,
                      liked ? 'Added to Liked Songs' : 'Removed from Liked Songs',
                    );
                  }
                } else if (value == 'download') {
                  showLumenToast(context, 'Downloading ${track.title}...');
                  await ref.read(libraryRepositoryProvider).downloadTrack(track);
                  if (context.mounted) {
                    showLumenToast(context, 'Saved for offline playback');
                  }
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'queue', child: Text('Add to Queue')),
                PopupMenuItem(value: 'like', child: Text('Like / Unlike')),
                PopupMenuItem(
                    value: 'download', child: Text('Download Offline')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RecentlyPlayedGrid extends ConsumerWidget {
  const _RecentlyPlayedGrid({required this.history});
  final List<Track> history;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 2.5,
      ),
      itemCount: history.take(4).length,
      itemBuilder: (context, index) {
        final track = history[index];
        return GestureDetector(
          onTap: () => ref
              .read(playbackControllerProvider)
              .playQueue(history, initialIndex: index),
          child: GlassContainer(
            borderRadius: BorderRadius.circular(16),
            color: LumenColors.glassFill,
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                TrackArtwork(
                  artworkUrl: track.artworkUrl,
                  size: 46,
                  borderRadius: 10,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        track.album.isNotEmpty ? track.album : track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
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
      },
    );
  }
}
