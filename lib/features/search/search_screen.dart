import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/glass_widgets.dart';
import '../../data/repositories/repository_providers.dart';
import '../../player/player_providers.dart';
import 'collection_screen.dart';
import 'explore_detail_screen.dart';
import 'moods_genres_screen.dart';

enum _SearchFilter { all, songs, albums, playlists, artists }

/// BitChord-modeled Explore + Search screen preserving Lumen's neon obsidian theme:
/// pill search field, segmented search filter tabs, 3 quick explore cards,
/// numbered trending shelf, and 2-column duotone MoodGenreSleeve cards.
class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({super.key});

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  Timer? _debounce;
  _SearchFilter _searchFilter = _SearchFilter.all;

  static const _moodGenreItems = <(String, Color)>[
    ('2010s', Color(0xFF34D399)),
    ('Reggae & caribbean', Color(0xFFFCD34D)),
    ('Energize', Color(0xFFFF2E93)),
    ('Country & Americana', Color(0xFF3B82F6)),
    ('J-Pop', Color(0xFFE879F9)),
    ('Feel good', Color(0xFF4ADE80)),
    ('Folk & acoustic', Color(0xFF16A34A)),
    ('Sleep', Color(0xFF8B5CF6)),
    ('Family', Color(0xFF22D3EE)),
    ('African', Color(0xFF22C55E)),
    ('Hip-hop', Color(0xFFF97316)),
    ('Gaming', Color(0xFF94A3B8)),
    ('Jazz', Color(0xFFA5B4FC)),
    ('Blues', Color(0xFF2563EB)),
    ('Indie & alternative', Color(0xFFC084FC)),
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
    setState(() => _searchFilter = _SearchFilter.all);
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
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 178),
        children: [
          const Text(
            'Explore',
            style: TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.7,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            onChanged: _onQueryChanged,
            onSubmitted: _onQuerySubmitted,
            textInputAction: TextInputAction.search,
            style: const TextStyle(fontSize: 14.5, color: Colors.white),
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
                        setState(() => _searchFilter = _SearchFilter.all);
                      },
                    )
                  : null,
              filled: true,
              fillColor: LumenColors.surfaceElevated.withValues(alpha: 0.78),
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(color: LumenColors.glassBorder),
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(
                  color: LumenColors.accent.withValues(alpha: 0.75),
                  width: 1.5,
                ),
              ),
            ),
          ),
          if (query.trim().isNotEmpty) ...[
            const SizedBox(height: 14),
            PillSegmentedControl<_SearchFilter>(
              options: _SearchFilter.values,
              selected: _searchFilter,
              labelBuilder: (f) => switch (f) {
                _SearchFilter.all => 'All',
                _SearchFilter.songs => 'Songs',
                _SearchFilter.albums => 'Albums',
                _SearchFilter.playlists => 'Playlists',
                _SearchFilter.artists => 'Artists',
              },
              onChanged: (next) => setState(() => _searchFilter = next),
            ),
            const SizedBox(height: 16),
            resultsAsync.when(
              loading: () => _buildSearchSkeleton(),
              error: (_, _) => const Padding(
                padding: EdgeInsets.only(top: 32),
                child: Text(
                  'Search failed. Please check your internet connection.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: LumenColors.textSecondary),
                ),
              ),
              data: (results) => _buildResults(results, query),
            ),
          ] else ...[
            const SizedBox(height: 20),
            _buildExploreActionCards(activeFilter),
            const SizedBox(height: 24),
            exploreAsync.when(
              loading: () => _buildExploreLoading(),
              error: (_, _) => const SizedBox.shrink(),
              data: (sections) => _buildExploreSections(sections),
            ),
            _buildBrowseCategories(),
          ],
        ],
      ),
    );
  }

  Widget _buildSearchSkeleton() {
    return Column(
      children: [
        for (var i = 0; i < 6; i++) ...[
          const Row(
            children: [
              LumenShimmerBox(width: 48, height: 48, borderRadius: 8),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LumenShimmerBox(width: 190, height: 14, borderRadius: 6),
                    SizedBox(height: 6),
                    LumenShimmerBox(width: 120, height: 11, borderRadius: 6),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _buildExploreActionCards(String? activeFilter) {
    return Row(
      children: [
        Expanded(
          child: _ExploreCard(
            icon: Icons.new_releases_outlined,
            accentColor: LumenColors.cyan,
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
            accentColor: LumenColors.accent,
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
            accentColor: LumenColors.violet,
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
          itemBuilder: (_, _) =>
              const LumenShimmerBox(width: 148, height: 148, borderRadius: 12),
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
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => CollectionScreen(item: item),
                        ),
                      );
                    },
                    child: SizedBox(
                      width: 152,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TrackArtwork(
                            artworkUrl: item.artworkUrl,
                            size: 152,
                            borderRadius: 12,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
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

  /// BitChord-style 2-column responsive Mood & Genre duotone sleeve grid.
  Widget _buildBrowseCategories() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Moods & genres',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 12),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.78,
          ),
          itemCount: _moodGenreItems.length,
          itemBuilder: (context, index) {
            final item = _moodGenreItems[index];
            return _MoodGenreSleeve(
              label: item.$1,
              accentColor: item.$2,
              onTap: () => _applyCategory(item.$1),
            );
          },
        ),
        const SizedBox(height: 16),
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

    final showSongs = _searchFilter == _SearchFilter.all ||
        _searchFilter == _SearchFilter.songs;
    final browseItems = <BrowseItem>[
      if (_searchFilter == _SearchFilter.all ||
          _searchFilter == _SearchFilter.albums)
        ...results.albums,
      if (_searchFilter == _SearchFilter.all ||
          _searchFilter == _SearchFilter.artists)
        ...results.artists,
      if (_searchFilter == _SearchFilter.all ||
          _searchFilter == _SearchFilter.playlists)
        ...results.playlists,
    ];

    if ((!showSongs || results.songs.isEmpty) && browseItems.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Text(
          'No matches in this filter category.',
          textAlign: TextAlign.center,
          style: TextStyle(color: LumenColors.textSecondary),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showSongs && results.songs.isNotEmpty) ...[
          const Text(
            'SONGS',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.1,
              color: LumenColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < results.songs.length; i++) ...[
            _SearchSongRow(
              track: results.songs[i],
              onTap: () => ref
                  .read(playbackControllerProvider)
                  .playQueue(results.songs, initialIndex: i),
            ),
            if (i < results.songs.length - 1)
              Divider(
                height: 1,
                indent: 62,
                color: Colors.white.withValues(alpha: 0.06),
              ),
          ],
        ],
        if (browseItems.isNotEmpty) ...[
          if (showSongs && results.songs.isNotEmpty) const SizedBox(height: 22),
          const Text(
            'COLLECTIONS & ARTISTS',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.1,
              color: LumenColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          for (final item in browseItems)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: TrackArtwork(
                artworkUrl: item.artworkUrl,
                size: 50,
                borderRadius: item.type == BrowseItemType.artist ? 25 : 10,
              ),
              title: Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
              subtitle: Text(
                item.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: LumenColors.textSecondary,
                ),
              ),
              trailing: const Icon(
                Icons.chevron_right_rounded,
                color: LumenColors.textMuted,
              ),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => CollectionScreen(item: item),
                  ),
                );
              },
            ),
        ],
      ],
    );
  }
}

/// BitChord-inspired Mood & Genre sleeve card (`ExploreScreen.kt`: left accent stripe + tinted obsidian card body).
class _MoodGenreSleeve extends StatelessWidget {
  const _MoodGenreSleeve({
    required this.label,
    required this.accentColor,
    required this.onTap,
  });

  final String label;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final mutedBase = Color.lerp(accentColor, LumenColors.obsidian, 0.72)!;
    final softRight = Color.lerp(accentColor, LumenColors.surface, 0.84)!;
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Container(
                width: 22,
                height: double.infinity,
                color: Color.lerp(accentColor, Colors.black, 0.12),
              ),
              Expanded(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [mutedBase, softRight],
                    ),
                  ),
                  alignment: Alignment.topLeft,
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      height: 1.2,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TrendingNumberedShelf extends ConsumerWidget {
  const _TrendingNumberedShelf({required this.tracks});
  final List<Track> tracks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pageCount = (tracks.length / 4).ceil();
    final currentId = ref.watch(currentTrackProvider).valueOrNull?.id;
    final isPlaying = ref.watch(isPlayingProvider).valueOrNull ?? false;

    return SizedBox(
      height: 256,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: pageCount,
        separatorBuilder: (_, _) => const SizedBox(width: 16),
        itemBuilder: (context, pageIdx) {
          final start = pageIdx * 4;
          final end = (start + 4).clamp(0, tracks.length);
          final columnTracks = tracks.sublist(start, end);

          return SizedBox(
            width: MediaQuery.of(context).size.width - 64,
            child: Column(
              children: [
                for (var i = 0; i < columnTracks.length; i++)
                  _TrendingRow(
                    rank: start + i + 1,
                    track: columnTracks[i],
                    isCurrent: columnTracks[i].id == currentId,
                    isPlaying: columnTracks[i].id == currentId && isPlaying,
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

class _TrendingRow extends ConsumerWidget {
  const _TrendingRow({
    required this.rank,
    required this.track,
    required this.isCurrent,
    required this.isPlaying,
    required this.onTap,
  });

  final int rank;
  final Track track;
  final bool isCurrent;
  final bool isPlaying;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return InkWell(
      onTap: onTap,
      onLongPress: () => TrackActionSheet.show(context, ref, track),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                TrackArtwork(
                  artworkUrl: track.artworkUrl,
                  size: 48,
                  borderRadius: 7,
                ),
                if (isCurrent && isPlaying)
                  const PlayingEqualizerBars(size: 20),
              ],
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 24,
              child: Text(
                '$rank',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: isCurrent
                      ? LumenColors.accent
                      : LumenColors.textSecondary,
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
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: isCurrent ? LumenColors.cyan : Colors.white,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    '${track.artist}${track.album.isNotEmpty ? ' • ${track.album}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: LumenColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(
                Icons.more_vert_rounded,
                size: 18,
                color: LumenColors.textSecondary,
              ),
              onPressed: () => TrackActionSheet.show(context, ref, track),
              visualDensity: VisualDensity.compact,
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
    required this.accentColor,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final Color accentColor;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 92,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected
              ? accentColor.withValues(alpha: 0.20)
              : LumenColors.surfaceElevated.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected
                ? accentColor
                : Colors.white.withValues(alpha: 0.09),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(icon, size: 22, color: accentColor),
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

class _SearchSongRow extends ConsumerWidget {
  const _SearchSongRow({required this.track, required this.onTap});

  final Track track;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentId = ref.watch(currentTrackProvider).valueOrNull?.id;
    final isPlaying = ref.watch(isPlayingProvider).valueOrNull ?? false;
    final isCurrent = currentId == track.id;

    return InkWell(
      onTap: onTap,
      onLongPress: () => TrackActionSheet.show(context, ref, track),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
        child: Row(
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                TrackArtwork(
                  artworkUrl: track.artworkUrl,
                  size: 50,
                  borderRadius: 8,
                ),
                if (isCurrent && isPlaying)
                  const PlayingEqualizerBars(size: 20),
              ],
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
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: isCurrent ? LumenColors.cyan : Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${track.artist}${track.album.isNotEmpty ? ' • ${track.album}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: LumenColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(
                Icons.more_vert_rounded,
                size: 20,
                color: LumenColors.textSecondary,
              ),
              onPressed: () => TrackActionSheet.show(context, ref, track),
            ),
          ],
        ),
      ),
    );
  }
}
