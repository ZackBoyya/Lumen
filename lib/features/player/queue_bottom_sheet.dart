import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/glass_widgets.dart';
import '../../player/player_providers.dart';

/// Interactive Up Next Queue view with drag-to-reorder and swipe-to-remove.
class QueueBottomSheet extends ConsumerWidget {
  const QueueBottomSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queueTracks = ref.watch(queueTracksProvider).valueOrNull ?? const [];
    final currentTrack = ref.watch(currentTrackProvider).valueOrNull;
    final handler = ref.watch(audioHandlerProvider);

    if (queueTracks.isEmpty) {
      return Center(
        child: Text(
          'Your queue is empty.',
          style: TextStyle(
            fontSize: 14,
            color: Colors.white.withValues(alpha: 0.6),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'UP NEXT QUEUE',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.0,
                  color: Colors.white.withValues(alpha: 0.7),
                ),
              ),
              Text(
                'Tap to play • Drag to reorder',
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.white.withValues(alpha: 0.5),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ReorderableListView.builder(
            buildDefaultDragHandles: false,
            itemCount: queueTracks.length,
            onReorderItem: (oldIndex, newIndex) {
              handler.moveQueueItem(oldIndex, newIndex);
            },
            proxyDecorator: (child, index, animation) {
              return Material(
                color: Colors.transparent,
                child: child,
              );
            },
            itemBuilder: (context, index) {
              final track = queueTracks[index];
              final isCurrent = currentTrack?.id == track.id;

              return Dismissible(
                key: ValueKey('queue_${track.id}_$index'),
                direction: queueTracks.length > 1
                    ? DismissDirection.endToStart
                    : DismissDirection.none,
                onDismissed: (_) => handler.removeQueueItemAt(index),
                background: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.only(right: 18),
                  alignment: Alignment.centerRight,
                  decoration: BoxDecoration(
                    color: LumenColors.accent.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(Icons.delete_outline_rounded,
                      color: Colors.white),
                ),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: isCurrent
                        ? Colors.white.withValues(alpha: 0.20)
                        : Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(16),
                    border: isCurrent
                        ? Border.all(
                            color: Colors.white.withValues(alpha: 0.22),
                          )
                        : null,
                  ),
                  child: ListTile(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                    leading: TrackArtwork(
                      artworkUrl: track.artworkUrl,
                      size: 42,
                      borderRadius: 10,
                    ),
                    title: Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: isCurrent ? LumenColors.amber : Colors.white,
                      ),
                    ),
                    subtitle: Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.white.withValues(alpha: 0.62),
                      ),
                    ),
                    trailing: ReorderableDragStartListener(
                      index: index,
                      child: Icon(
                        Icons.drag_handle_rounded,
                        color: Colors.white.withValues(alpha: 0.55),
                      ),
                    ),
                    onTap: () => handler.skipToQueueItem(index),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
