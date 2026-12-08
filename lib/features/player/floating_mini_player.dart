import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/glass_widgets.dart';
import '../../data/repositories/repository_providers.dart';
import '../../player/player_providers.dart';

final isNowPlayingOpenProvider = StateProvider<bool>((ref) => false);

/// Frosted stadium-pill floating mini-player matching BitChord (`MiniPlayer.kt`)
/// with Lumen neon obsidian glass styling, horizontal track swipe, and vertical
/// pull-up to expand into [NowPlayingScreen].
class FloatingMiniPlayer extends ConsumerStatefulWidget {
  const FloatingMiniPlayer({super.key});

  @override
  ConsumerState<FloatingMiniPlayer> createState() => _FloatingMiniPlayerState();
}

class _FloatingMiniPlayerState extends ConsumerState<FloatingMiniPlayer> {
  double _pullOffset = 0;

  @override
  Widget build(BuildContext context) {
    final isPlaying = ref.watch(isPlayingProvider).valueOrNull ?? false;
    final currentTrack = ref.watch(currentTrackProvider).valueOrNull;
    final resolvingTrack = ref.watch(resolvingTrackProvider);
    final isLoading =
        resolvingTrack != null && !(isPlaying && currentTrack?.id == resolvingTrack.id);
    final track = resolvingTrack ?? currentTrack;
    if (track == null) return const SizedBox.shrink();

    final position = ref.watch(positionProvider).valueOrNull ?? Duration.zero;
    final duration =
        ref.watch(durationProvider).valueOrNull ?? track.duration;
    final handler = ref.watch(audioHandlerProvider);

    final progress = duration.inMilliseconds > 0
        ? (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    return Transform.translate(
      offset: Offset(0, _pullOffset),
      child: GestureDetector(
        onTap: () => ref.read(isNowPlayingOpenProvider.notifier).state = true,
        onHorizontalDragEnd: (details) {
          final velocity = details.primaryVelocity ?? 0;
          if (velocity < -250) {
            handler.skipToNext();
          } else if (velocity > 250) {
            handler.skipToPrevious();
          }
        },
        onVerticalDragUpdate: (details) {
          if (details.delta.dy < 0 || _pullOffset < 0) {
            setState(() {
              _pullOffset =
                  (_pullOffset + details.delta.dy * 0.45).clamp(-36.0, 0.0);
            });
          }
        },
        onVerticalDragEnd: (details) {
          final pulledUp =
              _pullOffset < -16 || (details.primaryVelocity ?? 0) < -300;
          setState(() => _pullOffset = 0);
          if (pulledUp) {
            ref.read(isNowPlayingOpenProvider.notifier).state = true;
          }
        },
        onVerticalDragCancel: () => setState(() => _pullOffset = 0),
        child: GlassContainer(
          borderRadius: BorderRadius.circular(999),
          blurSigma: 32,
          color: LumenColors.glassMiniFill,
          border: Border.all(
            color: isPlaying
                ? LumenColors.accent.withValues(alpha: 0.28)
                : Colors.white.withValues(alpha: 0.12),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.54),
              blurRadius: 32,
              offset: const Offset(0, 12),
            ),
            if (isPlaying)
              BoxShadow(
                color: LumenColors.accent.withValues(alpha: 0.14),
                blurRadius: 24,
                offset: const Offset(0, 4),
              ),
          ],
          child: SizedBox(
            height: 56,
            child: Stack(
              children: [
                Padding(
                  // BitChord MiniPlayer spacing: 12px horizontal clears pill ends
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      TrackArtwork(
                        artworkUrl: track.artworkUrl,
                        size: 40,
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
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                            Text(
                              isLoading
                                  ? 'Resolving stream • ${track.artist}'
                                  : track.artist,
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
                      SizedBox(
                        width: 40,
                        height: 40,
                        child: isLoading
                            ? const Center(
                                child: SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2.2,
                                  ),
                                ),
                              )
                            : IconButton(
                                padding: EdgeInsets.zero,
                                onPressed: () =>
                                    isPlaying ? handler.pause() : handler.play(),
                                icon: Icon(
                                  isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 30,
                                ),
                              ),
                      ),
                      const SizedBox(width: 6),
                      SizedBox(
                        width: 40,
                        height: 40,
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          onPressed: handler.skipToNext,
                          icon: const Icon(
                            Icons.skip_next_rounded,
                            color: Colors.white,
                            size: 28,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  // Inset past the stadium pill curve (radius = 28)
                  left: 28,
                  right: 28,
                  bottom: 0,
                  child: Container(
                    height: 2,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: progress,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LumenColors.lumenGradient,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
