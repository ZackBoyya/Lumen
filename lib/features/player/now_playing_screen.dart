import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/track.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/artwork_palette.dart';
import '../../core/widgets/glass_widgets.dart';
import '../../data/local/settings_service.dart';
import '../../data/repositories/repository_providers.dart';
import '../../player/player_providers.dart';
import 'floating_mini_player.dart';
import 'mesh_gradient_background.dart';

enum NowPlayingMode { artwork, lyrics, audio, queue }

class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({
    super.key,
    this.lyricsBuilder,
    this.queueBuilder,
    this.onOpenStatsModal,
  });

  final WidgetBuilder? lyricsBuilder;
  final WidgetBuilder? queueBuilder;
  final VoidCallback? onOpenStatsModal;

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  NowPlayingMode _mode = NowPlayingMode.artwork;
  double _dragOffset = 0;
  bool _shuffle = false;
  int _repeatMode = 0; // 0 = off, 1 = all, 2 = one
  double _volume = 0.85;
  double? _scrubValue;

  void _close() {
    setState(() => _dragOffset = 0);
    ref.read(isNowPlayingOpenProvider.notifier).state = false;
  }

  void _toggleMode(NowPlayingMode target) {
    setState(() {
      _mode = _mode == target ? NowPlayingMode.artwork : target;
    });
  }

  String _formatDuration(Duration d) {
    final totalSec = d.inSeconds.clamp(0, 36000);
    final m = totalSec ~/ 60;
    final s = totalSec % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final isOpen = ref.watch(isNowPlayingOpenProvider);
    final track = ref.watch(currentTrackProvider).valueOrNull;
    final palette =
        ref.watch(artworkPaletteProvider).valueOrNull ?? ArtworkPalette.fallback;
    final isPlaying = ref.watch(isPlayingProvider).valueOrNull ?? false;
    final position = ref.watch(positionProvider).valueOrNull ?? Duration.zero;
    final duration =
        ref.watch(durationProvider).valueOrNull ?? track?.duration ?? Duration.zero;
    final handler = ref.watch(audioHandlerProvider);

    final screenHeight = MediaQuery.of(context).size.height;

    return IgnorePointer(
      ignoring: !isOpen,
      child: AnimatedSlide(
        offset: isOpen
            ? Offset(0, (_dragOffset / screenHeight).clamp(0.0, 1.0))
            : const Offset(0, 1),
        duration: _dragOffset > 0
            ? Duration.zero
            : const Duration(milliseconds: 480),
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: isOpen ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 300),
          child: Material(
            color: LumenColors.obsidian,
            child: GestureDetector(
              onVerticalDragUpdate: (details) {
                if (details.delta.dy > 0 || _dragOffset > 0) {
                  setState(() {
                    _dragOffset = (_dragOffset + details.delta.dy).clamp(0.0, screenHeight);
                  });
                }
              },
              onVerticalDragEnd: (details) {
                if (_dragOffset > 140 || (details.primaryVelocity ?? 0) > 700) {
                  _close();
                } else {
                  setState(() => _dragOffset = 0);
                }
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MeshGradientBackground(palette: palette),
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
                      child: track == null
                          ? const Center(child: Text('No track selected'))
                          : Column(
                              children: [
                                // Drag handle
                                GestureDetector(
                                  onTap: _close,
                                  child: Container(
                                    width: 46,
                                    height: 5,
                                    margin: const EdgeInsets.only(bottom: 12),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.32),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                  ),
                                ),

                                // Compact header in Lyrics / Queue / Audio modes
                                if (_mode != NowPlayingMode.artwork)
                                  _buildCompactHeader(track),

                                // Center stage
                                Expanded(
                                  child: _buildCenterStage(track, isPlaying),
                                ),

                                // Track info & quality badge (Artwork mode)
                                if (_mode == NowPlayingMode.artwork)
                                  _buildTrackMeta(track),

                                // Scrubbable progress slider
                                _buildProgressBar(position, duration, handler),
                                const SizedBox(height: 16),

                                // Transport controls
                                _buildControls(isPlaying, handler),
                                const SizedBox(height: 14),

                                // Volume slider
                                _buildVolumeSlider(handler),
                                const SizedBox(height: 12),

                                // Bottom mode toggles (Lyrics / Audio / Queue)
                                _buildBottomActions(),
                              ],
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCompactHeader(Track track) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          TrackArtwork(artworkUrl: track.artworkUrl, size: 48, borderRadius: 12),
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
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                Text(
                  track.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.white.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
          ),
          GestureDetector(
            onTap: () => setState(() => _mode = NowPlayingMode.artwork),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Text(
                'Done',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCenterStage(Track track, bool isPlaying) {
    switch (_mode) {
      case NowPlayingMode.artwork:
        return Center(
          child: AnimatedScale(
            scale: isPlaying ? 1.0 : 0.84,
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOutBack,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 310, maxHeight: 310),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isPlaying ? 0.72 : 0.48),
                    blurRadius: isPlaying ? 50 : 28,
                    offset: const Offset(0, 20),
                  ),
                ],
              ),
              child: AspectRatio(
                aspectRatio: 1,
                child: TrackArtwork(
                  artworkUrl: track.artworkUrl,
                  borderRadius: 20,
                ),
              ),
            ),
          ),
        );
      case NowPlayingMode.lyrics:
        return widget.lyricsBuilder?.call(context) ??
            const Center(child: Text('Lyrics loading...'));
      case NowPlayingMode.queue:
        return widget.queueBuilder?.call(context) ??
            const Center(child: Text('Queue'));
      case NowPlayingMode.audio:
        return _AudioSettingsPanel();
    }
  }

  Widget _buildTrackMeta(Track track) {
    final likedList = ref.watch(likedTracksProvider).valueOrNull ?? const [];
    final isLiked =
        track.isLiked || likedList.any((element) => element.id == track.id);

    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        color: Colors.white.withValues(alpha: 0.72),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () async {
                  final nowLiked = await ref
                      .read(libraryRepositoryProvider)
                      .toggleLike(track);
                  if (mounted) {
                    showLumenToast(
                      context,
                      nowLiked
                          ? 'Added to Liked Songs'
                          : 'Removed from Liked Songs',
                    );
                  }
                },
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.10),
                ),
                icon: Icon(
                  isLiked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  color: isLiked ? LumenColors.accent : Colors.white,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          GestureDetector(
            onTap: widget.onOpenStatsModal,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.graphic_eq_rounded,
                    size: 14,
                    color: LumenColors.amber,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    track.qualityBadge,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withValues(alpha: 0.95),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProgressBar(
    Duration position,
    Duration duration,
    dynamic handler,
  ) {
    final totalMs = duration.inMilliseconds.clamp(1, 36000000);
    final currentMs = _scrubValue ??
        position.inMilliseconds.clamp(0, totalMs).toDouble();

    return Column(
      children: [
        Slider(
          value: currentMs.clamp(0, totalMs.toDouble()),
          min: 0,
          max: totalMs.toDouble(),
          onChanged: (v) => setState(() => _scrubValue = v),
          onChangeEnd: (v) {
            handler.seek(Duration(milliseconds: v.round()));
            setState(() => _scrubValue = null);
          },
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _formatDuration(Duration(milliseconds: currentMs.round())),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: Colors.white.withValues(alpha: 0.6),
                ),
              ),
              Text(
                _formatDuration(duration),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: Colors.white.withValues(alpha: 0.6),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildControls(bool isPlaying, dynamic handler) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        IconButton(
          onPressed: () {
            setState(() => _shuffle = !_shuffle);
            showLumenToast(context, _shuffle ? 'Shuffle On' : 'Shuffle Off');
          },
          icon: Icon(
            Icons.shuffle_rounded,
            color: _shuffle
                ? LumenColors.accent
                : Colors.white.withValues(alpha: 0.55),
          ),
        ),
        IconButton(
          onPressed: handler.skipToPrevious,
          icon: const Icon(Icons.skip_previous_rounded,
              size: 38, color: Colors.white),
        ),
        GestureDetector(
          onTap: () => isPlaying ? handler.pause() : handler.play(),
          child: Container(
            width: 64,
            height: 64,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
            child: Icon(
              isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: 38,
              color: Colors.black,
            ),
          ),
        ),
        IconButton(
          onPressed: handler.skipToNext,
          icon: const Icon(Icons.skip_next_rounded,
              size: 38, color: Colors.white),
        ),
        IconButton(
          onPressed: () {
            setState(() => _repeatMode = (_repeatMode + 1) % 3);
            final label = switch (_repeatMode) {
              1 => 'Repeat All',
              2 => 'Repeat Track',
              _ => 'Repeat Off',
            };
            showLumenToast(context, label);
          },
          icon: Icon(
            _repeatMode == 2 ? Icons.repeat_one_rounded : Icons.repeat_rounded,
            color: _repeatMode > 0
                ? LumenColors.accent
                : Colors.white.withValues(alpha: 0.55),
          ),
        ),
      ],
    );
  }

  Widget _buildVolumeSlider(dynamic handler) {
    return Row(
      children: [
        Icon(Icons.volume_mute_rounded,
            size: 18, color: Colors.white.withValues(alpha: 0.5)),
        Expanded(
          child: Slider(
            value: _volume,
            min: 0,
            max: 1,
            onChanged: (v) {
              setState(() => _volume = v);
              handler.setVolume(v);
            },
          ),
        ),
        Icon(Icons.volume_up_rounded,
            size: 18, color: Colors.white.withValues(alpha: 0.5)),
      ],
    );
  }

  Widget _buildBottomActions() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        _ModeButton(
          icon: Icons.lyrics_outlined,
          label: 'Lyrics',
          active: _mode == NowPlayingMode.lyrics,
          onTap: () => _toggleMode(NowPlayingMode.lyrics),
        ),
        _ModeButton(
          icon: Icons.tune_rounded,
          label: 'Audio',
          active: _mode == NowPlayingMode.audio,
          onTap: () => _toggleMode(NowPlayingMode.audio),
        ),
        _ModeButton(
          icon: Icons.queue_music_rounded,
          label: 'Queue',
          active: _mode == NowPlayingMode.queue,
          onTap: () => _toggleMode(NowPlayingMode.queue),
        ),
      ],
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: active
              ? Colors.white.withValues(alpha: 0.20)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: active ? Colors.white : Colors.white.withValues(alpha: 0.6),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: active
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.6),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AudioSettingsPanel extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final handler = ref.read(audioHandlerProvider);
    final sleepRemaining = ref.watch(sleepTimerProvider).valueOrNull;

    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        Text(
          'AUDIO ENGINE & OUTPUT',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.0,
            color: Colors.white.withValues(alpha: 0.7),
          ),
        ),
        const SizedBox(height: 12),
        GlassContainer(
          borderRadius: BorderRadius.circular(18),
          color: LumenColors.glassFill,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Gapless Playback',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              'Zero silence between consecutive tracks',
              style: TextStyle(
                fontSize: 12,
                color: Colors.white.withValues(alpha: 0.6),
              ),
            ),
            activeTrackColor: LumenColors.emerald,
            value: settings.gaplessEnabled,
            onChanged: (val) {
              notifier.setGapless(val);
              handler.setGaplessEnabled(val);
            },
          ),
        ),
        const SizedBox(height: 12),
        GlassContainer(
          borderRadius: BorderRadius.circular(18),
          color: LumenColors.glassFill,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'True Crossfade',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      settings.crossfadeSeconds == 0
                          ? 'Off'
                          : '${settings.crossfadeSeconds}s',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              Slider(
                value: settings.crossfadeSeconds.toDouble(),
                min: 0,
                max: 12,
                divisions: 12,
                onChanged: (v) {
                  final sec = v.round();
                  notifier.setCrossfadeSeconds(sec);
                  handler.setCrossfadeSeconds(sec);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GlassContainer(
          borderRadius: BorderRadius.circular(18),
          color: LumenColors.glassFill,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Playback Speed',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    '${settings.playbackSpeed.toStringAsFixed(2)}x',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              Slider(
                value: settings.playbackSpeed,
                min: 0.5,
                max: 2.0,
                divisions: 6,
                onChanged: (v) {
                  notifier.setPlaybackSpeed(v);
                  handler.setSpeed(v);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GlassContainer(
          borderRadius: BorderRadius.circular(18),
          color: LumenColors.glassFill,
          padding: const EdgeInsets.all(16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Sleep Timer',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    sleepRemaining == null
                        ? 'Not active'
                        : 'Stops in ${sleepRemaining.inMinutes}m ${(sleepRemaining.inSeconds % 60).toString().padLeft(2, '0')}s',
                    style: TextStyle(
                      fontSize: 12,
                      color: sleepRemaining == null
                          ? Colors.white.withValues(alpha: 0.6)
                          : LumenColors.amber,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  if (sleepRemaining != null)
                    TextButton(
                      onPressed: handler.cancelSleepTimer,
                      child: const Text('Cancel'),
                    )
                  else ...[
                    TextButton(
                      onPressed: () =>
                          handler.startSleepTimer(const Duration(minutes: 15)),
                      child: const Text('15m'),
                    ),
                    TextButton(
                      onPressed: () =>
                          handler.startSleepTimer(const Duration(minutes: 30)),
                      child: const Text('30m'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
