import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/glass_widgets.dart';
import '../../data/repositories/repository_providers.dart';
import 'explore_detail_screen.dart';
import 'moods_genres_screen.dart';

class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({super.key});

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _moodsKey = GlobalKey();
  Timer? _debounce;

  static const _moodGenreItems = <(String, Color)>[
    ('2010s', Color(0xFF86EFAC)),
    ('Reggae & caribbean', Color(0xFFFDE047)),
    ('Energize', Color(0xFFFCD34D)),
    ('Country & Americana', Color(0xFF3B82F6)),
    ('J-Pop', Color(0xFFE879F9)),
    ('Feel good', Color(0xFF4ADE80)),
    ('Folk & acoustic', Color(0xFF16A34A)),
    ('Sleep', Color(0xFFA855F7)),
    ('Family', Color(0xFF38BDF8)),
    ('African', Color(0xFF22C55E)),
    ('Hip-hop', Color(0xFFEA580C)),
    ('Gaming', Color(0xFF94A3B8)),
    ('Jazz', Color(0xFFA5B4FC)),
    ('Blues', Color(0xFF2563EB)),
    ('Indie & alternative', Color(0xFF9CA3AF)),
    ('Malaysian', Color(0xFFEF4444)),
    ('Metal', Color(0xFF64748B)),
    ('Chill', Color(0xFF2DD4BF)),
    ('Focus', Color(0xFF6366F1)),
    ('2000s', Color(0xFF86EFAC)),
  ];

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) {
        ref.read(searchQueryProvider.notifier).state = value;
      }
    });
  }

  void _onQuerySubmitted(String value) {
    _debounce?.cancel();
    ref.read(searchQueryProvider.notifier).state = value;
  }

  void _applyCategory(String category) {
    _controller.text = category;
    ref.read(searchQueryProvider.notifier).state = category;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final query = ref.watch(searchQueryProvider);
    final resultsAsync = ref.watch(searchResultsProvider);
    final exploreAsync = ref.watch(exploreFeedProvider);
    final activeFilter = ref.watch(exploreFilterProvider);

    return RefreshIndicator(
      color: LumenColors.accent,
      backgroundColor: LumenColors.surface,
      onRefresh: () => ref.refresh(exploreFeedProvider.future),
      child: ListView(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 175),
        children: [
          const Text(
            'Explore',
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            onChanged: _onQueryChanged,
            onSubmitted: _onQuerySubmitted,
            textInputAction: TextInputAction.search,
            style: const TextStyle(fontSize: 14, color: Colors.white),
            decoration: InputDecoration(
              hintText: 'Search songs, albums, artists...',
              hintStyle: const TextStyle(color: LumenColors.textSecondary),
              prefixIcon: const Icon(
                Icons.search_rounded,
                color: LumenColors.textSecondary,
                size: 20,
              ),
              suffixIcon: _controller.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      color: LumenColors.textSecondary,
                      onPressed: () {
                        _controller.clear();
                        ref.read(searchQueryProvider.notifier).state = '';
                        setState(() {});
                      },
                    )
                  : null,
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.10),
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(
                  color: LumenColors.accent.withValues(alpha: 0.7),
                  width: 1.5,
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          if (query.trim().isNotEmpty)
            resultsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.only(top: 40),
                child: Center(
                  child: CircularProgressIndicator(color: LumenColors.accent),
                ),
              ),
              error: (_, _) => const Padding(
                padding: EdgeInsets.only(top: 32),
                child: Text(
                  'Search failed. Please check your internet connection.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: LumenColors.textSecondary),
                ),
              ),
              data: (results) => _buildResults(results, query),
            )
          else ...[
            // 3 Quick Cards: New releases, Charts, Moods & genres
            _buildExploreActionCards(activeFilter),
            const SizedBox(height: 24),

            // Explore Feed (New albums & singles, Charts, Trending)
            exploreAsync.when(
              loading: () => _buildExploreLoading(),
              error: (_, _) => const SizedBox.shrink(),
              data: (sections) => _buildExploreSections(sections),
            ),

            // Moods & genres grid
            _buildBrowseCategories(),
          ],
        ],
      ),
    );
  }

  Widget _buildExploreActionCards(String? activeFilter) {
    return Row(
      children: [
        Expanded(
          child: _ExploreCard(
            icon: Icons.new_releases_outlined,
            label: 'New releases',
            selected: false,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const ExploreDetailScreen(
                  title: 'New releases',
                  browseId: 'FEmusic_new_releases',
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _ExploreCard(
            icon: Icons.trending_up_rounded,
            label: 'Charts',
            selected: false,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const ExploreDetailScreen(
                  title: 'Charts',
                  browseId: 'FEmusic_charts',
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _ExploreCard(
            icon: Icons.sentiment_satisfied_alt_rounded,
            label: 'Moods & genres',
            selected: false,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) =>
                    MoodsGenresScreen(onCategorySelected: _applyCategory),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildExploreLoading() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: SizedBox(
        height: 170,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: 4,
          separatorBuilder: (_, _) => const SizedBox(width: 14),
          itemBuilder: (_, _) => Container(
            width: 144,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildExploreSections(List<HomeSection> sections) {
    final filtered = sections.where((section) {
      if (section.title.toLowerCase() == 'featured') return false;
      if (section.items.isNotEmpty &&
          section.items.every((item) => item.artworkUrl.isEmpty)) {
        return false;
      }
      return true;
    }).toList();
    if (filtered.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final section in filtered) ...[
          Text(
            section.title,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 12),
          if (section.items.isNotEmpty)
            SizedBox(
              height: 204,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: section.items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (context, index) {
                  final item = section.items[index];
                  return GestureDetector(
                    onTap: () async {
                      showLumenToast(context, 'Loading ${item.title}...');
                      final tracks = await ref
                          .read(musicRepositoryProvider)
                          .getBrowseTracks(item.id);
                      if (tracks.isNotEmpty) {
                        await ref
                            .read(playbackControllerProvider)
                            .playQueue(tracks);
                      } else if (context.mounted) {
                        showLumenToast(
                          context,
                          'No tracks found in ${item.title}',
                        );
                      }
                    },
                    child: SizedBox(
                      width: 148,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TrackArtwork(
                            artworkUrl: item.artworkUrl,
                            size: 148,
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
            )
          else if (section.tracks.isNotEmpty)
            _TrendingNumberedShelf(tracks: section.tracks),
          const SizedBox(height: 24),
        ],
      ],
    );
  }

  Widget _buildBrowseCategories() {
    final columnCount = (_moodGenreItems.length / 4).ceil();
    return Column(
      key: _moodsKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Moods & genres',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 224,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: columnCount,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, colIdx) {
              final start = colIdx * 4;
              final end = (start + 4).clamp(0, _moodGenreItems.length);
              final items = _moodGenreItems.sublist(start, end);
              return SizedBox(
                width: 162,
                child: Column(
                  children: [
                    for (var i = 0; i < items.length; i++)
                      Padding(
                        padding: EdgeInsets.only(bottom: i < 3 ? 10 : 0),
                        child: _MoodGenreTile(
                          label: items[i].$1,
                          accentColor: items[i].$2,
                          onTap: () => _applyCategory(items[i].$1),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 26),
      ],
    );
  }

  Widget _buildResults(SearchResults results, String query) {
    if (results.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Text(
          'No results found for "$query"',
          textAlign: TextAlign.center,
          style: const TextStyle(color: LumenColors.textSecondary),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (results.songs.isNotEmpty) ...[
          const Text(
            'TOP SONGS',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
              color: LumenColors.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < results.songs.length; i++)
            _SearchSongTile(
              track: results.songs[i],
              onTap: () => ref
                  .read(playbackControllerProvider)
                  .playQueue(results.songs, initialIndex: i),
            ),
        ],
        if (results.albums.isNotEmpty ||
            results.artists.isNotEmpty ||
            results.playlists.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text(
            'ALBUMS, ARTISTS & PLAYLISTS',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
              color: LumenColors.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          for (final item in [
            ...results.albums,
            ...results.artists,
            ...results.playlists,
          ])
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: TrackArtwork(
                artworkUrl: item.artworkUrl,
                size: 48,
                borderRadius: item.type == BrowseItemType.artist ? 24 : 12,
              ),
              title: Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                item.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  color: LumenColors.textSecondary,
                ),
              ),
              onTap: () async {
                final tracks = await ref
                    .read(musicRepositoryProvider)
                    .getBrowseTracks(item.id);
                if (tracks.isNotEmpty) {
                  await ref.read(playbackControllerProvider).playQueue(tracks);
                } else if (mounted) {
                  showLumenToast(
                    context,
                    'No playable tracks in ${item.title}',
                  );
                }
              },
            ),
        ],
      ],
    );
  }
}

class _MoodGenreTile extends StatelessWidget {
  const _MoodGenreTile({
    required this.label,
    required this.accentColor,
    required this.onTap,
  });

  final String label;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: LumenColors.surfaceElevated.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(8),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            Container(width: 5, height: double.infinity, color: accentColor),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                  height: 1.15,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}

/// 4-row horizontal paged numbered list matching YouTube Music's Trending section.
class _TrendingNumberedShelf extends ConsumerWidget {
  const _TrendingNumberedShelf({required this.tracks});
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
                  _TrendingRow(
                    rank: start + i + 1,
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

class _TrendingRow extends StatelessWidget {
  const _TrendingRow({
    required this.rank,
    required this.track,
    required this.onTap,
  });

  final int rank;
  final Track track;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            TrackArtwork(
              artworkUrl: track.artworkUrl,
              size: 48,
              borderRadius: 6,
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 22,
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
                    '${track.artist}${track.album.isNotEmpty ? ' • ${track.album}' : ''}',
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

class _ExploreCard extends StatelessWidget {
  const _ExploreCard({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        height: 92,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected
              ? LumenColors.accent.withValues(alpha: 0.22)
              : LumenColors.surfaceElevated.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? LumenColors.accent
                : Colors.white.withValues(alpha: 0.08),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(
              icon,
              size: 22,
              color: selected ? LumenColors.accent : Colors.white,
            ),
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                height: 1.15,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchSongTile extends ConsumerWidget {
  const _SearchSongTile({required this.track, required this.onTap});

  final Track track;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        leading: TrackArtwork(
          artworkUrl: track.artworkUrl,
          size: 48,
          borderRadius: 12,
        ),
        title: Text(
          track.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
        subtitle: Text(
          '${track.artist}${track.album.isNotEmpty ? ' • ${track.album}' : ''}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 12,
            color: LumenColors.textSecondary,
          ),
        ),
        trailing: IconButton(
          icon: const Icon(
            Icons.download_for_offline_outlined,
            color: Colors.white70,
          ),
          onPressed: () async {
            showLumenToast(context, 'Downloading ${track.title}...');
            final resolved = await ref
                .read(musicRepositoryProvider)
                .resolvePlayableTrack(track);
            if (resolved != null) {
              await ref.read(libraryRepositoryProvider).downloadTrack(resolved);
              if (context.mounted) {
                showLumenToast(context, 'Saved for offline playback');
              }
            }
          },
        ),
        onTap: onTap,
      ),
    );
  }
}
