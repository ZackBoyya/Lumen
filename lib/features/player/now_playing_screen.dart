import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/track.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/artwork_palette.dart';
import '../../core/widgets/glass_widgets.dart';
import '../../data/local/settings_service.dart';
import '../../data/repositories/repository_providers.dart';
import '../../player/audio_player_handler.dart';
import '../../player/player_providers.dart';
import 'floating_mini_player.dart';
import 'mesh_gradient_background.dart';

enum NowPlayingMode { artwork, lyrics, audio, queue }

/// Full-screen player inspired by BitChord (`NowPlayingScreen.kt` +
/// `PlayerControls.kt`) over Lumen's reactive artwork mesh gradient:
/// swipe-to-skip cover art, thin Apple-Music scrubber with centered quality pill,
/// remaining/total duration toggle, and live shuffle/repeat wiring.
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
  double _volume = 0.72;
  double? _scrubValue;
  bool _showTotalDuration = false;

  void _close() {
    setState(() {
      _dragOffset = 0;
      _mode = NowPlayingMode.artwork;
    });
    ref.read(isNowPlayingOpenProvider.notifier).state = false;
  }

  void _toggleMode(NowPlayingMode target) {
    setState(() {
      _mode = _mode == target ? NowPlayingMode.artwork : target;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isOpen = ref.watch(isNowPlayingOpenProvider);
    final isPlaying = ref.watch(isPlayingProvider).valueOrNull ?? false;
    final currentTrack = ref.watch(currentTrackProvider).valueOrNull;
    final resolvingTrack = ref.watch(resolvingTrackProvider);
    final isLoading = resolvingTrack != null &&
        !(isPlaying && currentTrack?.id == resolvingTrack.id);
    final track = resolvingTrack ?? currentTrack;
    final palette =
        ref.watch(artworkPaletteProvider).valueOrNull ?? ArtworkPalette.fallback;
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
            : const Duration(milliseconds: 440),
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: isOpen ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 280),
          child: Material(
            color: LumenColors.obsidian,
            child: GestureDetector(
              onVerticalDragUpdate: (details) {
                if (details.delta.dy > 0 || _dragOffset > 0) {
                  setState(() {
                    _dragOffset = (_dragOffset + details.delta.dy)
                        .clamp(0.0, screenHeight);
                  });
                }
              },
              onVerticalDragEnd: (details) {
                if (_dragOffset > 140 ||
                    (details.primaryVelocity ?? 0) > 700) {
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
                      padding: const EdgeInsets.fromLTRB(24, 10, 24, 20),
                      child: track == null
                          ? Column(
                              children: [
                                GestureDetector(
                                  onTap: _close,
                                  child: Container(
                                    width: 44,
                                    height: 5,
                                    margin: const EdgeInsets.only(bottom: 10),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.34),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Text('No track selected'),
                                        const SizedBox(height: 12),
                                        TextButton(
                                          onPressed: _close,
                                          child: const Text('Dismiss'),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            )
                          : Column(
                              children: [
                                _buildTopBar(track),
                                if (_mode != NowPlayingMode.artwork)
                                  _buildCompactHeader(track),
                                Expanded(
                                  child: _buildCenterStage(
                                    track,
                                    isPlaying,
                                    handler,
                                  ),
                                ),
                                if (_mode == NowPlayingMode.artwork)
                                  _buildTrackMeta(track, isLoading: isLoading),
                                _buildProgressBar(
                                  track,
                                  position,
                                  duration,
                                  handler,
                                ),
                                const SizedBox(height: 14),
                                _buildControls(isPlaying, isLoading, handler),
                                const SizedBox(height: 12),
                                _buildVolumeSlider(handler),
                                const SizedBox(height: 10),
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

  Widget _buildTopBar(Track track) {
    final originText = track.album.isNotEmpty
        ? 'Playing from ${track.album}'
        : 'Playing from YouTube Music';

    return Column(
      children: [
        GestureDetector(
          onTap: _close,
          child: Container(
            width: 44,
            height: 5,
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.34),
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ),
        if (_mode == NowPlayingMode.artwork)
          Row(
            children: [
              const SizedBox(width: 36),
              Expanded(
                child: Text(
                  originText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.72),
                    shadows: [
                      Shadow(
                        color: Colors.black.withValues(alpha: 0.45),
                        blurRadius: 4,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(
                width: 36,
                height: 36,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  onPressed: () => TrackActionSheet.show(context, ref, track),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.12),
                  ),
                  icon: const Icon(
                    Icons.more_horiz_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildCompactHeader(Track track) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      child: Row(
        children: [
          TrackArtwork(artworkUrl: track.artworkUrl, size: 48, borderRadius: 10),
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

  Widget _buildCenterStage(
    Track track,
    bool isPlaying,
    AudioPlayerHandler handler,
  ) {
    switch (_mode) {
      case NowPlayingMode.artwork:
        return Center(
          child: GestureDetector(
            onHorizontalDragEnd: (details) {
              final velocity = details.primaryVelocity ?? 0;
              if (velocity < -260) {
                handler.skipToNext();
              } else if (velocity > 260) {
                handler.skipToPrevious();
              }
            },
            child: AnimatedScale(
              scale: isPlaying ? 1.0 : 0.85,
              duration: const Duration(milliseconds: 420),
              curve: Curves.easeOutBack,
              child: Container(
                constraints:
                    const BoxConstraints(maxWidth: 320, maxHeight: 320),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color:
                          Colors.black.withValues(alpha: isPlaying ? 0.72 : 0.48),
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

  Widget _buildTrackMeta(Track track, {bool isLoading = false}) {
    final likedList = ref.watch(likedTracksProvider).valueOrNull ?? const [];
    final isLiked =
        track.isLiked || likedList.any((element) => element.id == track.id);

    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 10),
      child: Row(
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
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isLoading
                      ? 'Resolving stream • ${track.artist}'
                      : track.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    color: Colors.white.withValues(alpha: 0.74),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () async {
              final nowLiked =
                  await ref.read(libraryRepositoryProvider).toggleLike(track);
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
              backgroundColor: Colors.white.withValues(alpha: 0.12),
            ),
            icon: Icon(
              isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              color: isLiked ? LumenColors.accent : Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  /// BitChord `PlayerScrubber` layout: thin bar above + elapsed | Quality pill | remaining/total.
  Widget _buildProgressBar(
    Track track,
    Duration position,
    Duration duration,
    AudioPlayerHandler handler,
  ) {
    final totalMs = duration.inMilliseconds.clamp(1, 36000000);
    final currentMs = _scrubValue ??
        position.inMilliseconds.clamp(0, totalMs).toDouble();
    final currentDuration = Duration(milliseconds: currentMs.round());
    final remaining = duration - currentDuration;
    final rightLabel = _showTotalDuration || duration == Duration.zero
        ? _formatDuration(duration)
        : '-${_formatDuration(remaining.isNegative ? Duration.zero : remaining)}';

    return Column(
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: _scrubValue != null ? 5 : 3,
            activeTrackColor: Colors.white.withValues(alpha: 0.92),
            inactiveTrackColor: Colors.white.withValues(alpha: 0.24),
            thumbColor: Colors.white,
            thumbShape: RoundSliderThumbShape(
              enabledThumbRadius: _scrubValue != null ? 6 : 3.5,
            ),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
          ),
          child: Slider(
            value: currentMs.clamp(0, totalMs.toDouble()),
            min: 0,
            max: totalMs.toDouble(),
            onChanged: (v) => setState(() => _scrubValue = v),
            onChangeEnd: (v) {
              handler.seek(Duration(milliseconds: v.round()));
              setState(() => _scrubValue = null);
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Row(
            children: [
              Text(
                _formatDuration(currentDuration),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: Colors.white.withValues(alpha: 0.62),
                ),
              ),
              Expanded(
                child: Center(
                  child: GestureDetector(
                    onTap: widget.onOpenStatsModal,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.graphic_eq_rounded,
                            size: 12,
                            color: LumenColors.amber,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            track.qualityBadge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withValues(alpha: 0.92),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              GestureDetector(
                onTap: () =>
                    setState(() => _showTotalDuration = !_showTotalDuration),
                child: Text(
                  rightLabel,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: Colors.white.withValues(alpha: 0.62),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildControls(
    bool isPlaying,
    bool isLoading,
    AudioPlayerHandler handler,
  ) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        StreamBuilder<bool>(
          stream: handler.shuffleModeEnabledStream,
          initialData: false,
          builder: (context, snap) {
            final shuffleOn = snap.data ?? false;
            return IconButton(
              onPressed: () async {
                final next = !shuffleOn;
                await handler.setShuffleMode(
                  next
                      ? AudioServiceShuffleMode.all
                      : AudioServiceShuffleMode.none,
                );
                if (context.mounted) {
                  showLumenToast(
                    context,
                    next ? 'Shuffle On' : 'Shuffle Off',
                  );
                }
              },
              icon: Icon(
                Icons.shuffle_rounded,
                color: shuffleOn
                    ? LumenColors.accent
                    : Colors.white.withValues(alpha: 0.58),
              ),
            );
          },
        ),
        IconButton(
          onPressed: handler.skipToPrevious,
          icon: const Icon(
            Icons.skip_previous_rounded,
            size: 40,
            color: Colors.white,
          ),
        ),
        GestureDetector(
          onTap: isLoading
              ? null
              : () => isPlaying ? handler.pause() : handler.play(),
          child: Container(
            width: 68,
            height: 68,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
            child: isLoading
                ? const Center(
                    child: SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(
                        color: Colors.black,
                        strokeWidth: 2.8,
                      ),
                    ),
                  )
                : Icon(
                    isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    size: 40,
                    color: Colors.black,
                  ),
          ),
        ),
        IconButton(
          onPressed: handler.skipToNext,
          icon: const Icon(
            Icons.skip_next_rounded,
            size: 40,
            color: Colors.white,
          ),
        ),
        StreamBuilder<LoopMode>(
          stream: handler.loopModeStream,
          initialData: LoopMode.off,
          builder: (context, snap) {
            final loopMode = snap.data ?? LoopMode.off;
            return IconButton(
              onPressed: () async {
                final nextRepeat = switch (loopMode) {
                  LoopMode.off => AudioServiceRepeatMode.all,
                  LoopMode.all => AudioServiceRepeatMode.one,
                  LoopMode.one => AudioServiceRepeatMode.none,
                };
                await handler.setRepeatMode(nextRepeat);
                if (context.mounted) {
                  final label = switch (nextRepeat) {
                    AudioServiceRepeatMode.all => 'Repeat All',
                    AudioServiceRepeatMode.one => 'Repeat Track',
                    _ => 'Repeat Off',
                  };
                  showLumenToast(context, label);
                }
              },
              icon: Icon(
                loopMode == LoopMode.one
                    ? Icons.repeat_one_rounded
                    : Icons.repeat_rounded,
                color: loopMode != LoopMode.off
                    ? LumenColors.accent
                    : Colors.white.withValues(alpha: 0.58),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildVolumeSlider(AudioPlayerHandler handler) {
    return Row(
      children: [
        Icon(
          Icons.volume_mute_rounded,
          size: 18,
          color: Colors.white.withValues(alpha: 0.52),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            ),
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
        ),
        Icon(
          Icons.volume_up_rounded,
          size: 18,
          color: Colors.white.withValues(alpha: 0.52),
        ),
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

  String _formatDuration(Duration d) {
    final totalSecs = d.inSeconds.clamp(0, 86400);
    final mins = totalSecs ~/ 60;
    final secs = (totalSecs % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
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
