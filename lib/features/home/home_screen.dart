import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config/app_config.dart';
import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/glass_widgets.dart';
import '../../data/innertube/ytm_auth_service.dart';
import '../../data/repositories/repository_providers.dart';
import '../../player/player_providers.dart';
import '../auth/ytm_login_sheet.dart';
import '../search/collection_screen.dart';
import '../settings/settings_screen.dart';

/// Rich BitChord / YouTube Music-modeled Home feed featuring Speed Dial 3x3
/// tile grid, Recents, Song Mixes, Ranked Trending Songs, Quick Picks, and
/// personalized discovery shelves in Lumen's neon obsidian theme.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  static const _moods = [
    'All',
    'Energize',
    'Relax',
    'Focus',
    'Workout',
    'Chill',
    'Party',
    'Commute',
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final homeAsync = ref.watch(homeFeedProvider);
    final historyAsync = ref.watch(playHistoryProvider);
    final likedAsync = ref.watch(likedTracksProvider);
    final selectedMood = ref.watch(selectedMoodProvider);
    final auth = ref.watch(ytmAuthProvider);

    return RefreshIndicator(
      color: LumenColors.accent,
      backgroundColor: LumenColors.surface,
      onRefresh: () => ref.refresh(homeFeedProvider.future),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 178),
        children: [
          _buildHeader(context, ref, auth),
          const SizedBox(height: 16),
          if (!auth.isSignedIn) ...[
            _SignInBanner(onSignIn: () => YtmLoginSheet.show(context)),
            const SizedBox(height: 18),
          ] else ...[
            SignedInAccountBar(
              avatarUrl: auth.avatarUrl,
              displayName: auth.accountName,
              handle: auth.accountHandle,
              onTap: () => YtmLoginSheet.show(context),
            ),
            const SizedBox(height: 18),
          ],
          _buildMoodChips(ref, selectedMood),
          const SizedBox(height: 22),
          homeAsync.when(
            loading: () => _buildLoadingState(),
            error: (_, _) => _buildErrorState(ref),
            data: (sections) {
              if (sections.isEmpty) {
                return _buildErrorState(ref);
              }
              return _buildFeedContent(
                context,
                ref,
                sections: sections,
                history: historyAsync.valueOrNull ?? const <Track>[],
                liked: likedAsync.valueOrNull ?? const <Track>[],
                selectedMood: selectedMood,
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, WidgetRef ref, YtmAuthState auth) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LumenColors.lumenGradient,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  AppConfig.brandHeader,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.4,
                    color: LumenColors.accent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            const Text(
              'Listen Now',
              style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.7,
                color: Colors.white,
              ),
            ),
          ],
        ),
        Row(
          children: [
            GestureDetector(
              onTap: () => SettingsScreen.open(context),
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.08),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.14),
                    width: 0.8,
                  ),
                ),
                child: const Icon(
                  Icons.settings_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
            ),
            const SizedBox(width: 10),
            GestureDetector(
              onTap: () => YtmLoginSheet.show(context),
              child: LumenAccountAvatar(
                avatarUrl: auth.avatarUrl,
                displayName: auth.accountName,
                isSignedIn: auth.isSignedIn,
                size: 40,
                showOnlineBadge: true,
              ),
            ),
          ],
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
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: active
                    ? Colors.white
                    : LumenColors.surfaceElevated.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: active
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.10),
                ),
              ),
              child: Text(
                mood,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: active
                      ? LumenColors.obsidian
                      : Colors.white.withValues(alpha: 0.88),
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
    WidgetRef ref, {
    required List<HomeSection> sections,
    required List<Track> history,
    required List<Track> liked,
    required String selectedMood,
  }) {
    final widgets = <Widget>[];

    final filteredSections = _filterHomeSections(sections);

    // Mood-filtered view stays focused on mood results.
    if (selectedMood != 'All') {
      for (var i = 0; i < filteredSections.length; i++) {
        _appendGenericSection(ref, widgets, filteredSections[i], i);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: widgets,
      );
    }

    final consumedIndices = <int>{};

    // Identify dedicated sections from YouTube Music feed.
    int? speedDialIdx;
    int? trendingIdx;
    int? quickPicksIdx;
    final ytmMixItems = <BrowseItem>[];

    for (var i = 0; i < filteredSections.length; i++) {
      final sec = filteredSections[i];
      final lower = sec.title.toLowerCase();

      if (speedDialIdx == null &&
          sec.tracks.isNotEmpty &&
          (lower.contains('speed dial') || lower.contains('listen again'))) {
        speedDialIdx = i;
      }

      if (trendingIdx == null &&
          sec.tracks.isNotEmpty &&
          (lower.contains('trending') ||
              lower.contains('top songs') ||
              lower.contains('chart'))) {
        trendingIdx = i;
      }

      if (quickPicksIdx == null &&
          sec.tracks.isNotEmpty &&
          (lower.contains('quick picks') || lower.contains('start radio'))) {
        quickPicksIdx = i;
      }

      if (sec.items.isNotEmpty &&
          (lower.contains('mix') ||
              lower.contains('for you') ||
              lower.contains('radio'))) {
        ytmMixItems.addAll(sec.items);
        consumedIndices.add(i);
      }
    }

    final allFeedTracks = _dedupeTracks([
      for (final sec in filteredSections) ...sec.tracks,
    ]);

    // 1. SPEED DIAL (3x3 interactive tile grid)
    final speedDialTracks = _dedupeTracks([
      if (speedDialIdx != null) ...filteredSections[speedDialIdx].tracks,
      ...history.take(9),
      ...liked.take(9),
      if (quickPicksIdx != null) ...filteredSections[quickPicksIdx].tracks,
      ...allFeedTracks,
    ]).take(27).toList();

    if (speedDialIdx != null) {
      consumedIndices.add(speedDialIdx);
    }

    if (speedDialTracks.length >= 3) {
      widgets.add(_SectionHeader(
        title: 'Speed dial',
        subtitle: history.isNotEmpty || liked.isNotEmpty
            ? 'YOUR FAVORITES & TOP PICKS'
            : 'QUICK ACCESS',
        actionLabel: 'Play All',
        onAction: () => ref
            .read(playbackControllerProvider)
            .playQueue(speedDialTracks),
      ));
      widgets.add(const SizedBox(height: 12));
      widgets.add(_SpeedDialShelf(tracks: speedDialTracks));
      widgets.add(const SizedBox(height: 28));
    }

    // 2. RECENTS (dedicated horizontal history shelf when available)
    if (history.isNotEmpty) {
      widgets.add(_SectionHeader(
        title: 'Recents',
        subtitle: 'JUMP BACK IN',
        actionLabel: 'Play All',
        onAction: () =>
            ref.read(playbackControllerProvider).playQueue(history),
      ));
      widgets.add(const SizedBox(height: 12));
      widgets.add(_RecentsCarousel(history: history));
      widgets.add(const SizedBox(height: 28));
    }

    // 3. SONG MIXES (instant curated mixes + YouTube Music mixes)
    final songMixes = _buildSongMixCards(
      liked: liked,
      history: history,
      feedTracks: allFeedTracks,
      ytmMixItems: ytmMixItems,
    );
    if (songMixes.isNotEmpty) {
      widgets.add(const _SectionHeader(
        title: 'Song mixes',
        subtitle: 'MADE FOR YOUR LISTENING',
      ));
      widgets.add(const SizedBox(height: 12));
      widgets.add(_SongMixCarousel(mixes: songMixes));
      widgets.add(const SizedBox(height: 28));
    }

    // 4. TRENDING SONGS (ranked 4-row chart shelf)
    final trendingTracks = trendingIdx != null
        ? filteredSections[trendingIdx].tracks
        : allFeedTracks.skip(9).take(16).toList();
    if (trendingIdx != null) {
      consumedIndices.add(trendingIdx);
    }
    if (trendingTracks.isNotEmpty) {
      widgets.add(_SectionHeader(
        title: 'Trending songs',
        subtitle: 'POPULAR RIGHT NOW',
        actionLabel: 'Play All',
        onAction: () => ref
            .read(playbackControllerProvider)
            .playQueue(trendingTracks),
      ));
      widgets.add(const SizedBox(height: 12));
      widgets.add(_RankedSongShelf(tracks: trendingTracks));
      widgets.add(const SizedBox(height: 28));
    }

    // 5. QUICK PICKS (if distinct from Trending)
    if (quickPicksIdx != null && !consumedIndices.contains(quickPicksIdx)) {
      consumedIndices.add(quickPicksIdx);
      final qp = filteredSections[quickPicksIdx];
      widgets.add(_SectionHeader(
        title: qp.title,
        subtitle: qp.subtitle.isNotEmpty ? qp.subtitle : 'START RADIO FROM A SONG',
        actionLabel: 'Play All',
        onAction: () =>
            ref.read(playbackControllerProvider).playQueue(qp.tracks),
      ));
      widgets.add(const SizedBox(height: 12));
      widgets.add(_FourRowSongShelf(tracks: qp.tracks));
      widgets.add(const SizedBox(height: 28));
    }

    // 6. ALL OTHER DISCOVERY SHELVES (Albums, New Releases, Artists, Playlists, etc.)
    var extraIndex = 0;
    for (var i = 0; i < filteredSections.length; i++) {
      if (consumedIndices.contains(i)) continue;
      _appendGenericSection(ref, widgets, filteredSections[i], extraIndex++);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: widgets,
    );
  }

  static final RegExp _excludedRegionalPattern = RegExp(
    r'\b(tamil|indian|india|bollywood|kollywood|telugu|tollywood|hindi|punjabi|malayalam|kannada|bhojpuri|marathi|gujarati|desi|carnatic|hindustani)\b',
    caseSensitive: false,
  );

  /// Filters out Explore-only navigation shelves (e.g. "Featured") and
  /// non-Malaysian Tamil/Indian shelves or cards from the Home feed.
  static List<HomeSection> _filterHomeSections(List<HomeSection> sections) {
    final result = <HomeSection>[];
    for (final section in sections) {
      if (_isExploreNavigationShelf(section)) continue;
      if (_matchesExcludedRegional(section.title) ||
          _matchesExcludedRegional(section.subtitle)) {
        continue;
      }

      if (section.items.isNotEmpty) {
        final keptItems = section.items
            .where((item) =>
                !_matchesExcludedRegional(item.title) &&
                !_matchesExcludedRegional(item.subtitle))
            .toList();
        if (keptItems.isEmpty && section.tracks.isEmpty) continue;
        result.add(
          HomeSection(
            title: section.title,
            subtitle: section.subtitle,
            tracks: section.tracks,
            items: keptItems,
          ),
        );
      } else {
        result.add(section);
      }
    }
    return result;
  }

  static bool _matchesExcludedRegional(String text) =>
      text.isNotEmpty && _excludedRegionalPattern.hasMatch(text);

  /// Hides Explore-only navigation shelves (e.g. "Featured" containing
  /// New releases / Charts / Moods & genres tiles with no artwork).
  static bool _isExploreNavigationShelf(HomeSection section) {
    if (section.title.trim().toLowerCase() == 'featured') {
      return true;
    }
    if (section.tracks.isEmpty &&
        section.items.isNotEmpty &&
        section.items.every((item) => item.artworkUrl.isEmpty)) {
      return true;
    }
    return false;
  }

  void _appendGenericSection(
    WidgetRef ref,
    List<Widget> widgets,
    HomeSection section,
    int orderIndex,
  ) {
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
      widgets.add(_BrowseItemCarousel(items: section.items));
      widgets.add(const SizedBox(height: 26));
    } else if (section.tracks.length >= 6 && orderIndex <= 2) {
      widgets.add(_FourRowSongShelf(tracks: section.tracks));
      widgets.add(const SizedBox(height: 26));
    } else if (section.tracks.isNotEmpty) {
      widgets.add(_TrackCarousel(tracks: section.tracks));
      widgets.add(const SizedBox(height: 26));
    }
  }

  static List<Track> _dedupeTracks(Iterable<Track> tracks) {
    final seen = <String>{};
    final result = <Track>[];
    for (final t in tracks) {
      if (t.id.isEmpty || !seen.add(t.id)) continue;
      result.add(t);
    }
    return result;
  }

  static List<_SongMixCardData> _buildSongMixCards({
    required List<Track> liked,
    required List<Track> history,
    required List<Track> feedTracks,
    required List<BrowseItem> ytmMixItems,
  }) {
    final mixes = <_SongMixCardData>[];

    // Curated instant-playable Supermix
    final supermixTracks = _dedupeTracks([
      ...liked.take(6),
      ...history.take(6),
      ...feedTracks.take(12),
    ]);
    if (supermixTracks.length >= 2) {
      mixes.add(_SongMixCardData(
        title: 'My Supermix',
        subtitle: _artistPreview(supermixTracks),
        badge: 'SUPERMIX',
        artworkUrl: supermixTracks.first.artworkUrl,
        accentColors: const [LumenColors.accent, LumenColors.violet],
        tracks: supermixTracks,
      ));
    }

    if (liked.length >= 2) {
      mixes.add(_SongMixCardData(
        title: 'Favorites Mix',
        subtitle: _artistPreview(liked),
        badge: 'LIKED',
        artworkUrl: liked.first.artworkUrl,
        accentColors: const [LumenColors.accent, LumenColors.amber],
        tracks: liked.take(25).toList(),
      ));
    }

    if (history.length >= 2) {
      mixes.add(_SongMixCardData(
        title: 'Replay Mix',
        subtitle: _artistPreview(history),
        badge: 'REPLAY',
        artworkUrl: history.first.artworkUrl,
        accentColors: const [LumenColors.cyan, LumenColors.violet],
        tracks: history.take(25).toList(),
      ));
    }

    final historyIds = history.map((t) => t.id).toSet();
    final discoveryTracks =
        feedTracks.where((t) => !historyIds.contains(t.id)).take(20).toList();
    if (discoveryTracks.length >= 2) {
      mixes.add(_SongMixCardData(
        title: 'Discovery Mix',
        subtitle: _artistPreview(discoveryTracks),
        badge: 'DISCOVER',
        artworkUrl: discoveryTracks.first.artworkUrl,
        accentColors: const [LumenColors.emerald, LumenColors.cyan],
        tracks: discoveryTracks,
      ));
    }

    // Append real YouTube Music Mix / Radio playlists from FEmusic_home.
    final seenMixTitles = mixes.map((m) => m.title.toLowerCase()).toSet();
    const palettes = [
      [LumenColors.violet, LumenColors.cyan],
      [LumenColors.accent, LumenColors.violet],
      [LumenColors.amber, LumenColors.accent],
      [LumenColors.emerald, LumenColors.violet],
    ];
    for (var i = 0; i < ytmMixItems.length; i++) {
      final item = ytmMixItems[i];
      if (!seenMixTitles.add(item.title.toLowerCase())) continue;
      mixes.add(_SongMixCardData(
        title: item.title,
        subtitle: item.subtitle.isNotEmpty ? item.subtitle : 'YouTube Music Mix',
        badge: 'YTM MIX',
        artworkUrl: item.artworkUrl,
        accentColors: palettes[i % palettes.length],
        browseItem: item,
      ));
    }

    return mixes;
  }

  static String _artistPreview(List<Track> tracks) {
    final artists = <String>[];
    for (final t in tracks) {
      final a = t.artist.trim();
      if (a.isNotEmpty && !artists.contains(a)) {
        artists.add(a);
        if (artists.length >= 3) break;
      }
    }
    return artists.isNotEmpty ? artists.join(', ') : '${tracks.length} songs';
  }

  Widget _buildLoadingState() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const LumenShimmerBox(width: 120, height: 22, borderRadius: 8),
        const SizedBox(height: 14),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
          ),
          itemCount: 9,
          itemBuilder: (_, _) =>
              const LumenShimmerBox(width: 100, height: 100, borderRadius: 12),
        ),
        const SizedBox(height: 22),
        const LumenShimmerBox(width: 150, height: 22, borderRadius: 8),
        const SizedBox(height: 14),
        SizedBox(
          height: 196,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: 3,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (_, _) => const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LumenShimmerBox(width: 152, height: 152, borderRadius: 12),
                SizedBox(height: 10),
                LumenShimmerBox(width: 120, height: 13, borderRadius: 6),
                SizedBox(height: 5),
                LumenShimmerBox(width: 82, height: 11, borderRadius: 6),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildErrorState(WidgetRef ref) {
    return GlassContainer(
      borderRadius: BorderRadius.circular(20),
      color: LumenColors.glassFill,
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          const Icon(
            Icons.wifi_off_rounded,
            size: 38,
            color: LumenColors.textSecondary,
          ),
          const SizedBox(height: 12),
          const Text(
            'Unable to reach YouTube Music feed',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          const Text(
            'Pull down or tap retry to reconnect.',
            style: TextStyle(fontSize: 13, color: LumenColors.textSecondary),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: LumenColors.accent,
              foregroundColor: Colors.white,
              shape: const StadiumBorder(),
            ),
            onPressed: () => ref.invalidate(homeFeedProvider),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

/// Swipeable 3x3 Speed Dial tile grid modeled on YouTube Music / BitChord.
class _SpeedDialShelf extends ConsumerStatefulWidget {
  const _SpeedDialShelf({required this.tracks});
  final List<Track> tracks;

  @override
  ConsumerState<_SpeedDialShelf> createState() => _SpeedDialShelfState();
}

class _SpeedDialShelfState extends ConsumerState<_SpeedDialShelf> {
  final PageController _pageController = PageController();
  int _activePage = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tracks = widget.tracks;
    final pageCount = (tracks.length / 9).ceil().clamp(1, 3);
    final currentId = ref.watch(currentTrackProvider).valueOrNull?.id;
    final isPlaying = ref.watch(isPlayingProvider).valueOrNull ?? false;

    final availableWidth = MediaQuery.of(context).size.width - 40;
    final tileSize = ((availableWidth - 20) / 3).clamp(84.0, 148.0);
    final rowsOnFirstPage = (tracks.length.clamp(1, 9) / 3).ceil();
    final gridHeight = rowsOnFirstPage * tileSize + (rowsOnFirstPage - 1) * 10;

    return Column(
      children: [
        SizedBox(
          height: gridHeight,
          child: PageView.builder(
            controller: _pageController,
            itemCount: pageCount,
            onPageChanged: (idx) => setState(() => _activePage = idx),
            itemBuilder: (context, pageIdx) {
              final start = pageIdx * 9;
              final end = (start + 9).clamp(0, tracks.length);
              final pageTracks = tracks.sublist(start, end);

              return GridView.builder(
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1,
                ),
                itemCount: pageTracks.length,
                itemBuilder: (context, idx) {
                  final globalIndex = start + idx;
                  final track = pageTracks[idx];
                  final isCurrent = track.id == currentId;

                  return GestureDetector(
                    onTap: () => ref
                        .read(playbackControllerProvider)
                        .playQueue(tracks, initialIndex: globalIndex),
                    onLongPress: () =>
                        TrackActionSheet.show(context, ref, track),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          TrackArtwork(
                            artworkUrl: track.artworkUrl,
                            borderRadius: 12,
                            showBorder: false,
                          ),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.12),
                                  Colors.black.withValues(alpha: 0.82),
                                ],
                                stops: const [0.35, 0.62, 1.0],
                              ),
                            ),
                          ),
                          if (isCurrent)
                            Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: LumenColors.accent,
                                  width: 1.6,
                                ),
                              ),
                            ),
                          if (isCurrent && isPlaying)
                            const Positioned(
                              top: 7,
                              right: 7,
                              child: PlayingEqualizerBars(size: 16),
                            ),
                          Positioned(
                            left: 7,
                            right: 7,
                            bottom: 6,
                            child: Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color:
                                    isCurrent ? LumenColors.cyan : Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        if (pageCount > 1) ...[
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(pageCount, (idx) {
              final active = idx == _activePage;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: active ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  color: active
                      ? LumenColors.accent
                      : Colors.white.withValues(alpha: 0.24),
                ),
              );
            }),
          ),
        ],
      ],
    );
  }
}

/// Horizontal scrollable Recents shelf for instant jump-back-in listening.
class _RecentsCarousel extends ConsumerWidget {
  const _RecentsCarousel({required this.history});
  final List<Track> history;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentId = ref.watch(currentTrackProvider).valueOrNull?.id;
    final isPlaying = ref.watch(isPlayingProvider).valueOrNull ?? false;
    final items = history.take(16).toList();

    return SizedBox(
      height: 174,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final track = items[index];
          final isCurrent = track.id == currentId;

          return GestureDetector(
            onTap: () => ref
                .read(playbackControllerProvider)
                .playQueue(items, initialIndex: index),
            onLongPress: () => TrackActionSheet.show(context, ref, track),
            child: SizedBox(
              width: 124,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      TrackArtwork(
                        artworkUrl: track.artworkUrl,
                        size: 124,
                        borderRadius: 12,
                      ),
                      if (isCurrent && isPlaying)
                        const PlayingEqualizerBars(size: 22),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: isCurrent ? LumenColors.cyan : Colors.white,
                    ),
                  ),
                  Text(
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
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

class _SongMixCardData {
  const _SongMixCardData({
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.artworkUrl,
    required this.accentColors,
    this.tracks,
    this.browseItem,
  });

  final String title;
  final String subtitle;
  final String badge;
  final String artworkUrl;
  final List<Color> accentColors;
  final List<Track>? tracks;
  final BrowseItem? browseItem;
}

/// Vibrant Song Mix carousel supporting both instant-playable local mixes and
/// YouTube Music mixes.
class _SongMixCarousel extends ConsumerWidget {
  const _SongMixCarousel({required this.mixes});
  final List<_SongMixCardData> mixes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SizedBox(
      height: 214,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: mixes.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, index) {
          final mix = mixes[index];
          return GestureDetector(
            onTap: () {
              final tracks = mix.tracks;
              if (tracks != null && tracks.isNotEmpty) {
                ref.read(playbackControllerProvider).playQueue(tracks);
              } else if (mix.browseItem != null) {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => CollectionScreen(item: mix.browseItem!),
                  ),
                );
              }
            },
            child: SizedBox(
              width: 162,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 162,
                    height: 162,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          TrackArtwork(
                            artworkUrl: mix.artworkUrl,
                            size: 162,
                            borderRadius: 16,
                            showBorder: false,
                          ),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  mix.accentColors.first
                                      .withValues(alpha: 0.42),
                                  Colors.black.withValues(alpha: 0.15),
                                  mix.accentColors.last.withValues(alpha: 0.65),
                                ],
                              ),
                            ),
                          ),
                          Positioned(
                            top: 10,
                            left: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.58),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.22),
                                  width: 0.7,
                                ),
                              ),
                              child: Text(
                                mix.badge,
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.9,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            right: 10,
                            bottom: 10,
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.black.withValues(alpha: 0.62),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.25),
                                  width: 0.8,
                                ),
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
                    ),
                  ),
                  const SizedBox(height: 9),
                  Text(
                    mix.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    mix.subtitle,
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

/// Ranked 4-row horizontal paged shelf for Trending Songs / Charts.
class _RankedSongShelf extends ConsumerWidget {
  const _RankedSongShelf({required this.tracks});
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
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, pageIdx) {
          final start = pageIdx * 4;
          final end = (start + 4).clamp(0, tracks.length);
          final columnTracks = tracks.sublist(start, end);

          return SizedBox(
            width: MediaQuery.of(context).size.width - 64,
            child: Column(
              children: [
                for (var i = 0; i < columnTracks.length; i++)
                  _CompactTrackRow(
                    track: columnTracks[i],
                    rank: start + i + 1,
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

class _SignInBanner extends StatelessWidget {
  const _SignInBanner({required this.onSignIn});
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onSignIn,
      child: GlassContainer(
        borderRadius: BorderRadius.circular(18),
        color: LumenColors.surfaceElevated.withValues(alpha: 0.72),
        border: Border.all(
          color: LumenColors.accent.withValues(alpha: 0.30),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                gradient: LumenColors.lumenGradient,
              ),
              child: const Icon(
                Icons.person_outline_rounded,
                color: Colors.white,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sign in to YouTube Music',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Sync mixes, library playlists & age-restricted tracks',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: LumenColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: LumenColors.accent.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: LumenColors.accent.withValues(alpha: 0.45),
                ),
              ),
              child: const Text(
                'Connect',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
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
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (subtitle.isNotEmpty) ...[
                Text(
                  subtitle.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                    color: LumenColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
              ],
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.35,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
        if (actionLabel != null && onAction != null)
          GestureDetector(
            onTap: onAction,
            child: Padding(
              padding: const EdgeInsets.only(left: 12, bottom: 2),
              child: Text(
                actionLabel!,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: LumenColors.accent,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Clean BitChord `ShelfCard` carousel without intrusive corner overlays.
class _BrowseItemCarousel extends StatelessWidget {
  const _BrowseItemCarousel({required this.items});
  final List<BrowseItem> items;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 204,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, index) {
          final item = items[index];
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
                    borderRadius:
                        item.type == BrowseItemType.artist ? 76 : 12,
                  ),
                  const SizedBox(height: 10),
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
                      fontSize: 12.5,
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
    final currentId = ref.watch(currentTrackProvider).valueOrNull?.id;
    final isPlaying = ref.watch(isPlayingProvider).valueOrNull ?? false;

    return SizedBox(
      height: 202,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: tracks.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, index) {
          final track = tracks[index];
          final isCurrent = track.id == currentId;
          return GestureDetector(
            onTap: () => ref
                .read(playbackControllerProvider)
                .playQueue(tracks, initialIndex: index),
            onLongPress: () => TrackActionSheet.show(context, ref, track),
            child: SizedBox(
              width: 152,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      TrackArtwork(
                        artworkUrl: track.artworkUrl,
                        size: 152,
                        borderRadius: 12,
                      ),
                      if (isCurrent && isPlaying)
                        const PlayingEqualizerBars(size: 26),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: isCurrent ? LumenColors.cyan : Colors.white,
                    ),
                  ),
                  Text(
                    track.artist,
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
          );
        },
      ),
    );
  }
}

/// 4-row horizontal paged shelf matching BitChord `RecentShelf` (`CompactTrackRow`).
class _FourRowSongShelf extends ConsumerWidget {
  const _FourRowSongShelf({required this.tracks});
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
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, pageIdx) {
          final start = pageIdx * 4;
          final end = (start + 4).clamp(0, tracks.length);
          final columnTracks = tracks.sublist(start, end);

          return SizedBox(
            width: MediaQuery.of(context).size.width - 64,
            child: Column(
              children: [
                for (var i = 0; i < columnTracks.length; i++)
                  _CompactTrackRow(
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

class _CompactTrackRow extends ConsumerWidget {
  const _CompactTrackRow({
    required this.track,
    required this.isCurrent,
    required this.isPlaying,
    required this.onTap,
    this.rank,
  });

  final Track track;
  final bool isCurrent;
  final bool isPlaying;
  final VoidCallback onTap;
  final int? rank;

  Color _rankColor(int position) {
    return switch (position) {
      1 => LumenColors.accent,
      2 => LumenColors.cyan,
      3 => LumenColors.violet,
      _ => LumenColors.textSecondary,
    };
  }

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
            if (rank != null) ...[
              SizedBox(
                width: 24,
                child: Text(
                  '$rank',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: _rankColor(rank!),
                  ),
                ),
              ),
              const SizedBox(width: 6),
            ],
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
                  const SizedBox(height: 1),
                  Text(
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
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
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
      ),
    );
  }
}
