import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../data/lyrics/lrc_parser.dart';
import '../../data/lyrics/lyrics_service.dart';
import '../../player/player_providers.dart';

/// Apple Music-inspired synced lyrics view with active line spring scaling,
/// soft blur on inactive lines, and tap-to-seek.
class SyncedLyricsView extends ConsumerStatefulWidget {
  const SyncedLyricsView({super.key});

  @override
  ConsumerState<SyncedLyricsView> createState() => _SyncedLyricsViewState();
}

class _SyncedLyricsViewState extends ConsumerState<SyncedLyricsView> {
  final ScrollController _scrollController = ScrollController();
  int _lastActiveIndex = -1;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  int _findActiveIndex(List<LyricLine> lines, Duration position) {
    var active = 0;
    for (var i = 0; i < lines.length; i++) {
      if (position >= lines[i].timestamp) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }

  void _scrollToActive(int index) {
    if (index == _lastActiveIndex || !_scrollController.hasClients) return;
    _lastActiveIndex = index;
    final targetOffset = (index * 68.0 - 110.0).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    _scrollController.animateTo(
      targetOffset,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final lyricsAsync = ref.watch(trackLyricsProvider);
    final position = ref.watch(positionProvider).valueOrNull ?? Duration.zero;
    final handler = ref.watch(audioHandlerProvider);

    return lyricsAsync.when(
      loading: () => const Center(
        child: CircularProgressIndicator(color: Colors.white70),
      ),
      error: (_, _) => _emptyState('Unable to load lyrics right now.'),
      data: (result) {
        if (result.isEmpty) {
          return _emptyState('No lyrics available for this track.');
        }

        if (!result.isSynced) {
          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              result.plainLyrics,
              style: TextStyle(
                fontSize: 20,
                height: 1.55,
                fontWeight: FontWeight.w600,
                color: Colors.white.withValues(alpha: 0.85),
              ),
            ),
          );
        }

        final lines = result.syncedLines;
        final activeIdx = _findActiveIndex(lines, position);

        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _scrollToActive(activeIdx);
        });

        return ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.only(top: 24, bottom: 96),
          itemCount: lines.length,
          itemBuilder: (context, index) {
            final line = lines[index];
            final isActive = index == activeIdx;
            final isPast = index < activeIdx;

            return GestureDetector(
              onTap: () {
                handler.seek(line.timestamp);
                if (!handler.isPlaying) {
                  handler.play();
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: AnimatedScale(
                  scale: isActive ? 1.02 : 0.95,
                  alignment: Alignment.centerLeft,
                  duration: const Duration(milliseconds: 380),
                  curve: Curves.easeOutCubic,
                  child: AnimatedOpacity(
                    opacity: isActive ? 1.0 : (isPast ? 0.42 : 0.32),
                    duration: const Duration(milliseconds: 350),
                    child: ImageFiltered(
                      imageFilter: isActive
                          ? ImageFilter.blur(sigmaX: 0, sigmaY: 0)
                          : ImageFilter.blur(sigmaX: 1.3, sigmaY: 1.3),
                      child: Text(
                        line.text,
                        style: TextStyle(
                          fontSize: 24,
                          height: 1.28,
                          fontWeight: FontWeight.w700,
                          color: isActive
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.72),
                          shadows: isActive
                              ? [
                                  Shadow(
                                    color: Colors.white.withValues(alpha: 0.35),
                                    blurRadius: 18,
                                  ),
                                ]
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _emptyState(String message) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.lyrics_outlined,
            size: 42,
            color: Colors.white.withValues(alpha: 0.35),
          ),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: LumenColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
