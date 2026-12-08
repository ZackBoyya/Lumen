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

/// BitChord-modeled Home feed combining crisp wordmark header, sign-in banner,
/// 4-row horizontal paged Quick Picks/Recents rows, clean artwork shelves,
/// and Lumen's neon obsidian/magenta/violet/cyan palette.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  static const _moods = ['All', 'Energize', 'Relax', 'Focus', 'Workout', 'Chill'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final homeAsync = ref.watch(homeFeedProvider);
    final historyAsync = ref.watch(playHistoryProvider);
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
              return _buildFeedContent(context, ref, sections, historyAsync);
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
    WidgetRef ref,
    List<HomeSection> sections,
    AsyncValue<List<Track>> historyAsync,
  ) {
    final history = historyAsync.valueOrNull ?? const <Track>[];
    final widgets = <Widget>[];

    for (var sIdx = 0; sIdx < sections.length; sIdx++) {
      final section = sections[sIdx];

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
      } else if (section.tracks.length >= 6 && sIdx <= 1) {
        widgets.add(_FourRowSongShelf(tracks: section.tracks));
        widgets.add(const SizedBox(height: 26));
      } else if (section.tracks.isNotEmpty) {
        widgets.add(_TrackCarousel(tracks: section.tracks));
        widgets.add(const SizedBox(height: 26));
      }

      if (sIdx == 0 && history.isNotEmpty) {
        widgets.add(const _SectionHeader(title: 'Recents'));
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
        const LumenShimmerBox(width: 140, height: 22, borderRadius: 8),
        const SizedBox(height: 14),
        for (var i = 0; i < 4; i++) ...[
          const Row(
            children: [
              LumenShimmerBox(width: 48, height: 48, borderRadius: 8),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LumenShimmerBox(width: 180, height: 14, borderRadius: 6),
                    SizedBox(height: 6),
                    LumenShimmerBox(width: 110, height: 11, borderRadius: 6),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        const SizedBox(height: 14),
        const LumenShimmerBox(width: 160, height: 22, borderRadius: 8),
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
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                  color: Colors.white,
                ),
              ),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    color: LumenColors.textSecondary,
                  ),
                ),
              ],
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
  });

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

class _RecentlyPlayedGrid extends ConsumerWidget {
  const _RecentlyPlayedGrid({required this.history});
  final List<Track> history;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentId = ref.watch(currentTrackProvider).valueOrNull?.id;
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 2.55,
      ),
      itemCount: history.take(4).length,
      itemBuilder: (context, index) {
        final track = history[index];
        final isCurrent = track.id == currentId;
        return GestureDetector(
          onTap: () => ref
              .read(playbackControllerProvider)
              .playQueue(history, initialIndex: index),
          onLongPress: () => TrackActionSheet.show(context, ref, track),
          child: GlassContainer(
            borderRadius: BorderRadius.circular(14),
            color: LumenColors.glassFill,
            border: Border.all(
              color: isCurrent
                  ? LumenColors.accent.withValues(alpha: 0.45)
                  : LumenColors.glassBorder,
            ),
            padding: const EdgeInsets.all(9),
            child: Row(
              children: [
                TrackArtwork(
                  artworkUrl: track.artworkUrl,
                  size: 44,
                  borderRadius: 8,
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
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: isCurrent ? LumenColors.cyan : Colors.white,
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
