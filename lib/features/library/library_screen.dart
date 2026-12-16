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
import '../settings/settings_screen.dart';

enum LibraryFilter { playlists, liked, downloads, history, local }

/// BitChord-modeled Library tab featuring hairline folder rows
/// (Liked Songs, Offline Downloads, Listening History, On Device Music),
/// a "+ New Playlist" leading shelf tile beside playlist cards, and seamless
/// in-tab detail views so the floating bottom pill stays anchored.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  LibraryFilter? _activeFolder;

  Future<void> _showCreatePlaylistDialog() async {
    final controller = TextEditingController();
    final created = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: LumenColors.modalSurface,
        title: const Text('New Playlist'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Playlist name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: LumenColors.accent,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (created != null && created.isNotEmpty) {
      await ref.read(libraryRepositoryProvider).createPlaylist(created);
      if (mounted) {
        showLumenToast(context, 'Created "$created"');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_activeFolder != null) {
      return _buildFolderDetail(_activeFolder!);
    }

    final auth = ref.watch(ytmAuthProvider);
    final likedCount = ref.watch(likedTracksProvider).valueOrNull?.length ?? 0;
    final downloadCount =
        ref.watch(downloadedTracksProvider).valueOrNull?.length ?? 0;
    final historyCount =
        ref.watch(playHistoryProvider).valueOrNull?.length ?? 0;
    final localCount = ref.watch(localTracksProvider).valueOrNull?.length ?? 0;
    final playlistsAsync = ref.watch(playlistsProvider);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 178),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Library',
              style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.7,
                color: Colors.white,
              ),
            ),
            Row(
              children: [
                IconButton(
                  onPressed: () async {
                    if (!auth.isSignedIn) {
                      await YtmLoginSheet.show(context);
                    } else {
                      final res = await ref
                          .read(ytmSyncControllerProvider)
                          .syncLibrary();
                      if (context.mounted) {
                        showLumenToast(
                          context,
                          'Synced ${res.likedCount} liked songs & ${res.playlistCount} playlists',
                        );
                      }
                    }
                  },
                  icon: Icon(
                    Icons.sync_rounded,
                    color: auth.isSignedIn
                        ? LumenColors.emerald
                        : LumenColors.textSecondary,
                  ),
                  tooltip: 'Sync YouTube Music',
                ),
                IconButton(
                  onPressed: _showCreatePlaylistDialog,
                  icon: const Icon(Icons.add_circle_outline_rounded),
                  color: LumenColors.accent,
                  tooltip: 'Create Playlist',
                ),
                IconButton(
                  onPressed: () => SettingsScreen.open(context),
                  icon: const Icon(Icons.settings_rounded),
                  color: Colors.white,
                  tooltip: 'Settings',
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (auth.isSignedIn) ...[
          SignedInAccountBar(
            avatarUrl: auth.avatarUrl,
            displayName: auth.accountName,
            handle: auth.accountHandle,
            onTap: () => YtmLoginSheet.show(context),
          ),
          const SizedBox(height: 14),
        ],

        // BitChord LibraryLinkList (hairline folder rows)
        _LibraryLinkList(
          links: [
            _LibraryLinkItem(
              icon: Icons.favorite_rounded,
              iconColor: LumenColors.accent,
              title: 'Liked Songs',
              count: likedCount,
              onTap: () => setState(() => _activeFolder = LibraryFilter.liked),
            ),
            _LibraryLinkItem(
              icon: Icons.download_done_rounded,
              iconColor: LumenColors.emerald,
              title: 'Offline Downloads',
              count: downloadCount,
              onTap: () =>
                  setState(() => _activeFolder = LibraryFilter.downloads),
            ),
            _LibraryLinkItem(
              icon: Icons.history_rounded,
              iconColor: LumenColors.cyan,
              title: 'Listening History',
              count: historyCount,
              onTap: () =>
                  setState(() => _activeFolder = LibraryFilter.history),
            ),
            _LibraryLinkItem(
              icon: Icons.folder_open_rounded,
              iconColor: LumenColors.violet,
              title: 'On Device Music',
              count: localCount,
              onTap: () => setState(() => _activeFolder = LibraryFilter.local),
            ),
          ],
        ),

        const SizedBox(height: 24),

        // BitChord Playlists Shelf with leading "+ New Playlist" tile
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Playlists',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
                color: Colors.white,
              ),
            ),
            GestureDetector(
              onTap: _showCreatePlaylistDialog,
              child: const Text(
                'New Playlist',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: LumenColors.accent,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        playlistsAsync.when(
          loading: () => const SizedBox(
            height: 196,
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Text('Error: $e'),
          data: (playlists) => SizedBox(
            height: 204,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: playlists.length + 1,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return _NewPlaylistCard(onTap: _showCreatePlaylistDialog);
                }
                final playlist = playlists[index - 1];
                return _PlaylistShelfCard(playlist: playlist);
              },
            ),
          ),
        ),

        if (!auth.isSignedIn) ...[
          const SizedBox(height: 26),
          GlassContainer(
            borderRadius: BorderRadius.circular(18),
            color: LumenColors.glassFill,
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                const Icon(
                  Icons.cloud_sync_rounded,
                  size: 32,
                  color: LumenColors.cyan,
                ),
                const SizedBox(height: 10),
                const Text(
                  'Connect YouTube Music',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Bring over your saved playlists and Liked Music automatically.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: LumenColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: LumenColors.accent,
                    foregroundColor: Colors.white,
                    shape: const StadiumBorder(),
                  ),
                  onPressed: () => YtmLoginSheet.show(context),
                  child: const Text('Sign In'),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildFolderDetail(LibraryFilter folder) {
    final (title, provider, emptyIcon, emptyTitle, emptySubtitle, offlineBadge) =
        switch (folder) {
      LibraryFilter.liked => (
          'Liked Songs',
          likedTracksProvider,
          Icons.favorite_border_rounded,
          'No Liked Songs',
          'Tap the heart icon on any track to save it here.',
          false,
        ),
      LibraryFilter.downloads => (
          'Offline Downloads',
          downloadedTracksProvider,
          Icons.download_done_rounded,
          'No Offline Downloads',
          'Download songs to listen without an internet connection.',
          true,
        ),
      LibraryFilter.history => (
          'Listening History',
          playHistoryProvider,
          Icons.history_rounded,
          'No Listening History',
          'Tracks you play will appear here.',
          false,
        ),
      LibraryFilter.local || LibraryFilter.playlists => (
          'On Device Music',
          localTracksProvider,
          Icons.folder_open_rounded,
          'No Local Audio Files',
          'Local FLAC/MP3/M4A files scanned from device appear here.',
          false,
        ),
    };

    final tracksAsync = ref.watch(provider);
    final tracks = tracksAsync.valueOrNull ?? const <Track>[];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 178),
      children: [
        Row(
          children: [
            GestureDetector(
              onTap: () => setState(() => _activeFolder = null),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.arrow_back_ios_new_rounded,
                      size: 14,
                      color: LumenColors.accent,
                    ),
                    SizedBox(width: 4),
                    Text(
                      'Library',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: LumenColors.accent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          title,
          style: const TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
            color: Colors.white,
          ),
        ),
        if (tracks.isNotEmpty) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: LumenColors.accent,
                    foregroundColor: Colors.white,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: () =>
                      ref.read(playbackControllerProvider).playQueue(tracks),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Play'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor:
                        LumenColors.surfaceElevated.withValues(alpha: 0.9),
                    foregroundColor: Colors.white,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: () {
                    final shuffled = List<Track>.of(tracks)..shuffle();
                    ref.read(playbackControllerProvider).playQueue(shuffled);
                  },
                  icon: const Icon(Icons.shuffle_rounded, size: 19),
                  label: const Text('Shuffle'),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        _TrackStreamList(
          provider: provider,
          emptyIcon: emptyIcon,
          emptyTitle: emptyTitle,
          emptySubtitle: emptySubtitle,
          showOfflineBadge: offlineBadge,
        ),
      ],
    );
  }
}

class _LibraryLinkItem {
  const _LibraryLinkItem({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.count,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final int count;
  final VoidCallback onTap;
}

class _LibraryLinkList extends StatelessWidget {
  const _LibraryLinkList({required this.links});
  final List<_LibraryLinkItem> links;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < links.length; i++) ...[
          InkWell(
            onTap: links[i].onTap,
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              height: 54,
              child: Row(
                children: [
                  Icon(links[i].icon, color: links[i].iconColor, size: 22),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      links[i].title,
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w500,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  if (links[i].count > 0)
                    Text(
                      '${links[i].count}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: LumenColors.textSecondary,
                      ),
                    ),
                  const SizedBox(width: 6),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: LumenColors.textMuted,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
          if (i < links.length - 1)
            Divider(
              height: 1,
              indent: 38,
              color: Colors.white.withValues(alpha: 0.08),
            ),
        ],
      ],
    );
  }
}

class _NewPlaylistCard extends StatelessWidget {
  const _NewPlaylistCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 152,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 152,
              height: 152,
              decoration: BoxDecoration(
                color: LumenColors.surfaceElevated.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: LumenColors.accent.withValues(alpha: 0.35),
                ),
              ),
              alignment: Alignment.center,
              child: const Icon(
                Icons.add_rounded,
                size: 38,
                color: LumenColors.accent,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'New Playlist',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            const Text(
              'Create a collection',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                color: LumenColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaylistShelfCard extends ConsumerWidget {
  const _PlaylistShelfCard({required this.playlist});
  final PlaylistModel playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return GestureDetector(
      onTap: () async {
        final tracks = await ref
            .read(libraryRepositoryProvider)
            .watchPlaylistTracks(playlist.id)
            .first;
        if (tracks.isNotEmpty) {
          await ref.read(playbackControllerProvider).playQueue(tracks);
        } else if (context.mounted) {
          showLumenToast(context, '${playlist.name} is empty');
        }
      },
      onLongPress: () async {
        final confirm = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: LumenColors.modalSurface,
            title: Text('Delete "${playlist.name}"?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text(
                  'Delete',
                  style: TextStyle(color: LumenColors.accent),
                ),
              ),
            ],
          ),
        );
        if (confirm == true) {
          await ref.read(libraryRepositoryProvider).deletePlaylist(playlist.id);
        }
      },
      child: SizedBox(
        width: 152,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 152,
              height: 152,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: LumenColors.lumenGradient,
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.10),
                  width: 0.8,
                ),
              ),
              child: const Icon(
                Icons.queue_music_rounded,
                color: Colors.white,
                size: 46,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              playlist.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            Text(
              '${playlist.trackCount} tracks',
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
  }
}

class _TrackStreamList extends ConsumerWidget {
  const _TrackStreamList({
    required this.provider,
    required this.emptyIcon,
    required this.emptyTitle,
    required this.emptySubtitle,
    this.showOfflineBadge = false,
  });

  final StreamProvider<List<Track>> provider;
  final IconData emptyIcon;
  final String emptyTitle;
  final String emptySubtitle;
  final bool showOfflineBadge;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncTracks = ref.watch(provider);
    final currentId = ref.watch(currentTrackProvider).valueOrNull?.id;
    final isPlaying = ref.watch(isPlayingProvider).valueOrNull ?? false;

    return asyncTracks.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Text('Error: $e'),
      data: (tracks) {
        if (tracks.isEmpty) {
          return _EmptyLibraryView(
            icon: emptyIcon,
            title: emptyTitle,
            subtitle: emptySubtitle,
          );
        }
        return Column(
          children: [
            for (var i = 0; i < tracks.length; i++) ...[
              InkWell(
                onTap: () => ref
                    .read(playbackControllerProvider)
                    .playQueue(tracks, initialIndex: i),
                onLongPress: () =>
                    TrackActionSheet.show(context, ref, tracks[i]),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Stack(
                        alignment: Alignment.center,
                        children: [
                          TrackArtwork(
                            artworkUrl: tracks[i].artworkUrl,
                            size: 48,
                            borderRadius: 7,
                          ),
                          if (tracks[i].id == currentId && isPlaying)
                            const PlayingEqualizerBars(size: 20),
                        ],
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tracks[i].title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: tracks[i].id == currentId
                                    ? LumenColors.cyan
                                    : Colors.white,
                              ),
                            ),
                            Text(
                              tracks[i].artist,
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
                      if (showOfflineBadge)
                        Container(
                          margin: const EdgeInsets.only(right: 4),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: LumenColors.emerald.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text(
                            '↓ Offline',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: LumenColors.emerald,
                            ),
                          ),
                        ),
                      IconButton(
                        icon: const Icon(
                          Icons.more_vert_rounded,
                          size: 19,
                          color: LumenColors.textSecondary,
                        ),
                        onPressed: () =>
                            TrackActionSheet.show(context, ref, tracks[i]),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                ),
              ),
              if (i < tracks.length - 1)
                Divider(
                  height: 1,
                  indent: 60,
                  color: Colors.white.withValues(alpha: 0.06),
                ),
            ],
          ],
        );
      },
    );
  }
}

class _EmptyLibraryView extends StatelessWidget {
  const _EmptyLibraryView({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
      child: Column(
        children: [
          Icon(icon, size: 44, color: LumenColors.textMuted),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              color: LumenColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
