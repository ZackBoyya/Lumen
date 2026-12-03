import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/glass_widgets.dart';
import '../../data/innertube/ytm_auth_service.dart';
import '../../data/repositories/repository_providers.dart';
import '../auth/ytm_login_sheet.dart';

enum LibraryFilter { playlists, liked, downloads, history, local }

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  LibraryFilter _filter = LibraryFilter.playlists;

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
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 160),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Library',
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.6,
                color: Colors.white,
              ),
            ),
            Row(
              children: [
                IconButton(
                  onPressed: () async {
                    final auth = ref.read(ytmAuthProvider);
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
                    color: ref.watch(ytmAuthProvider).isSignedIn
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
              ],
            ),
          ],
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _FilterPill(
                label: 'Playlists',
                selected: _filter == LibraryFilter.playlists,
                onTap: () => setState(() => _filter = LibraryFilter.playlists),
              ),
              _FilterPill(
                label: 'Liked Songs',
                selected: _filter == LibraryFilter.liked,
                onTap: () => setState(() => _filter = LibraryFilter.liked),
              ),
              _FilterPill(
                label: 'Offline Downloads',
                selected: _filter == LibraryFilter.downloads,
                onTap: () => setState(() => _filter = LibraryFilter.downloads),
              ),
              _FilterPill(
                label: 'History',
                selected: _filter == LibraryFilter.history,
                onTap: () => setState(() => _filter = LibraryFilter.history),
              ),
              _FilterPill(
                label: 'Local Files',
                selected: _filter == LibraryFilter.local,
                onTap: () => setState(() => _filter = LibraryFilter.local),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        _buildFilterBody(),
      ],
    );
  }

  Widget _buildFilterBody() {
    switch (_filter) {
      case LibraryFilter.playlists:
        final playlistsAsync = ref.watch(playlistsProvider);
        return playlistsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Text('Error: $e'),
          data: (playlists) {
            if (playlists.isEmpty) {
              return _EmptyLibraryView(
                icon: Icons.queue_music_rounded,
                title: 'No Playlists Yet',
                subtitle: 'Tap + above to create your first custom playlist.',
              );
            }
            return Column(
              children: [
                for (final playlist in playlists)
                  _PlaylistTile(playlist: playlist),
              ],
            );
          },
        );
      case LibraryFilter.liked:
        return _TrackStreamList(
          provider: likedTracksProvider,
          emptyIcon: Icons.favorite_border_rounded,
          emptyTitle: 'No Liked Songs',
          emptySubtitle: 'Tap the heart icon on any track to save it here.',
        );
      case LibraryFilter.downloads:
        return _TrackStreamList(
          provider: downloadedTracksProvider,
          emptyIcon: Icons.download_done_rounded,
          emptyTitle: 'No Offline Downloads',
          emptySubtitle: 'Download songs to listen without an internet connection.',
          showOfflineBadge: true,
        );
      case LibraryFilter.history:
        return _TrackStreamList(
          provider: playHistoryProvider,
          emptyIcon: Icons.history_rounded,
          emptyTitle: 'No Listening History',
          emptySubtitle: 'Tracks you play will appear here.',
        );
      case LibraryFilter.local:
        return _TrackStreamList(
          provider: localTracksProvider,
          emptyIcon: Icons.folder_open_rounded,
          emptyTitle: 'No Local Audio Files',
          emptySubtitle: 'Local FLAC/MP3/M4A files scanned from device appear here.',
        );
    }
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? LumenColors.accent
                : Colors.white.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : const Color(0xFFD4D4D8),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlaylistTile extends ConsumerWidget {
  const _PlaylistTile({required this.playlist});
  final PlaylistModel playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      leading: Container(
        width: 54,
        height: 54,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          gradient: LumenColors.lumenGradient,
        ),
        child: const Icon(Icons.music_note_rounded, color: Colors.white),
      ),
      title: Text(
        playlist.name,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        '${playlist.trackCount} tracks',
        style: const TextStyle(fontSize: 12, color: LumenColors.textSecondary),
      ),
      trailing: IconButton(
        icon: const Icon(Icons.delete_outline_rounded, size: 20),
        color: LumenColors.textSecondary,
        onPressed: () =>
            ref.read(libraryRepositoryProvider).deletePlaylist(playlist.id),
      ),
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
            for (var i = 0; i < tracks.length; i++)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: TrackArtwork(
                  artworkUrl: tracks[i].artworkUrl,
                  size: 48,
                  borderRadius: 12,
                ),
                title: Text(
                  tracks[i].title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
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
                trailing: showOfflineBadge
                    ? Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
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
                      )
                    : null,
                onTap: () => ref
                    .read(playbackControllerProvider)
                    .playQueue(tracks, initialIndex: i),
              ),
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
