import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/track.dart';
import '../../data/repositories/repository_providers.dart';
import '../../player/player_providers.dart';
import '../theme/app_theme.dart';

/// Frosted-glass container matching the Apple Music / BitChord translucent surfaces.
class GlassContainer extends StatelessWidget {
  const GlassContainer({
    super.key,
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.blurSigma = 28,
    this.color = LumenColors.glassBarFill,
    this.border,
    this.padding,
    this.boxShadow,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double blurSigma;
  final Color color;
  final Border? border;
  final EdgeInsetsGeometry? padding;
  final List<BoxShadow>? boxShadow;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: boxShadow,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: color,
              borderRadius: borderRadius,
              border: border ??
                  Border.all(
                    color: LumenColors.glassBorder,
                    width: 1,
                  ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Cached album/track artwork with hairline border & neon obsidian gradient fallback.
class TrackArtwork extends StatelessWidget {
  const TrackArtwork({
    super.key,
    required this.artworkUrl,
    this.size,
    this.borderRadius = 12,
    this.showBorder = true,
  });

  final String artworkUrl;
  final double? size;
  final double borderRadius;
  final bool showBorder;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    final placeholder = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LumenColors.lumenGradient,
      ),
      child: Icon(
        Icons.music_note_rounded,
        color: Colors.white.withValues(alpha: 0.8),
        size: (size ?? 64) * 0.42,
      ),
    );

    final Widget image = artworkUrl.isEmpty
        ? placeholder
        : ClipRRect(
            borderRadius: radius,
            child: CachedNetworkImage(
              imageUrl: artworkUrl,
              width: size,
              height: size,
              fit: BoxFit.cover,
              placeholder: (_, _) => placeholder,
              errorWidget: (_, _, _) => placeholder,
            ),
          );

    if (!showBorder) return image;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.10),
          width: 0.8,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: image,
    );
  }
}

/// Animated 3-bar equalizer overlay rendered on active playing thumbnails (BitChord `SearchPlayingBars`).
class PlayingEqualizerBars extends StatefulWidget {
  const PlayingEqualizerBars({
    super.key,
    this.size = 24,
    this.color = Colors.white,
    this.showBackdrop = true,
  });

  final double size;
  final Color color;
  final bool showBackdrop;

  @override
  State<PlayingEqualizerBars> createState() => _PlayingEqualizerBarsState();
}

class _PlayingEqualizerBarsState extends State<PlayingEqualizerBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: widget.showBackdrop
          ? BoxDecoration(
              color: Colors.black.withValues(alpha: 0.52),
              borderRadius: BorderRadius.circular(8),
            )
          : null,
      child: SizedBox(
        width: widget.size,
        height: widget.size * 0.72,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = _controller.value;
            final h1 = 0.35 + 0.65 * ((t * 1.4) % 1.0);
            final h2 = 0.45 + 0.55 * (((1.0 - t) * 1.3 + 0.2) % 1.0);
            final h3 = 0.30 + 0.70 * (((t + 0.55) * 1.2) % 1.0);
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _bar(h1),
                _bar(h2),
                _bar(h3),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _bar(double factor) {
    return Container(
      width: (widget.size * 0.18).clamp(2.5, 4.5),
      height: (widget.size * 0.72 * factor).clamp(3.0, widget.size),
      decoration: BoxDecoration(
        color: widget.color,
        borderRadius: BorderRadius.circular(999),
      ),
    );
  }
}

/// BitChord-inspired sliding frosted pill segmented control matching Lumen's neon theme.
class PillSegmentedControl<T> extends StatelessWidget {
  const PillSegmentedControl({
    super.key,
    required this.options,
    required this.selected,
    required this.labelBuilder,
    required this.onChanged,
  });

  final List<T> options;
  final T selected;
  final String Function(T value) labelBuilder;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: LumenColors.surface.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: LumenColors.glassBorder),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: options.map((option) {
            final isSelected = option == selected;
            return GestureDetector(
              onTap: () => onChanged(option),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                  color: isSelected
                      ? LumenColors.accent.withValues(alpha: 0.22)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  border: isSelected
                      ? Border.all(
                          color: LumenColors.accent.withValues(alpha: 0.55),
                          width: 1,
                        )
                      : null,
                ),
                child: Text(
                  labelBuilder(option),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected
                        ? Colors.white
                        : LumenColors.textSecondary,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

/// Subtle obsidian shimmer box matching BitChord skeleton cards & rows.
class LumenShimmerBox extends StatefulWidget {
  const LumenShimmerBox({
    super.key,
    this.width,
    this.height,
    this.borderRadius = 12,
  });

  final double? width;
  final double? height;
  final double borderRadius;

  @override
  State<LumenShimmerBox> createState() => _LumenShimmerBoxState();
}

class _LumenShimmerBoxState extends State<LumenShimmerBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final alpha = 0.05 + 0.06 * _controller.value;
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: alpha),
            borderRadius: BorderRadius.circular(widget.borderRadius),
          ),
        );
      },
    );
  }
}

/// Frosted track actions bottom sheet replacing compact popup menus.
class TrackActionSheet {
  TrackActionSheet._();

  static Future<void> show(
    BuildContext context,
    WidgetRef ref,
    Track track,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.6),
      isScrollControlled: true,
      builder: (sheetCtx) => GlassContainer(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        blurSigma: 36,
        color: LumenColors.modalSurface.withValues(alpha: 0.94),
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          MediaQuery.of(sheetCtx).padding.bottom + 18,
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Row(
                children: [
                  TrackArtwork(
                    artworkUrl: track.artworkUrl,
                    size: 52,
                    borderRadius: 10,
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
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${track.artist}${track.album.isNotEmpty ? ' • ${track.album}' : ''}',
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
                ],
              ),
              const SizedBox(height: 16),
              Divider(height: 1, color: Colors.white.withValues(alpha: 0.08)),
              _ActionRow(
                icon: Icons.play_arrow_rounded,
                iconColor: LumenColors.cyan,
                label: 'Play Now',
                onTap: () {
                  Navigator.pop(sheetCtx);
                  ref.read(playbackControllerProvider).playSingle(track);
                },
              ),
              _ActionRow(
                icon: Icons.playlist_add_rounded,
                iconColor: LumenColors.violet,
                label: 'Add to Up Next Queue',
                onTap: () async {
                  Navigator.pop(sheetCtx);
                  final resolved = await ref
                          .read(musicRepositoryProvider)
                          .resolvePlayableTrack(track) ??
                      track;
                  await ref.read(audioHandlerProvider).appendToQueue(resolved);
                  if (context.mounted) {
                    showLumenToast(context, 'Added to Up Next');
                  }
                },
              ),
              _ActionRow(
                icon: Icons.favorite_rounded,
                iconColor: LumenColors.accent,
                label: 'Like / Unlike Song',
                onTap: () async {
                  Navigator.pop(sheetCtx);
                  final liked = await ref
                      .read(libraryRepositoryProvider)
                      .toggleLike(track);
                  if (context.mounted) {
                    showLumenToast(
                      context,
                      liked ? 'Added to Liked Songs' : 'Removed from Liked Songs',
                    );
                  }
                },
              ),
              _ActionRow(
                icon: Icons.download_for_offline_outlined,
                iconColor: LumenColors.emerald,
                label: 'Download for Offline',
                onTap: () async {
                  Navigator.pop(sheetCtx);
                  showLumenToast(context, 'Downloading ${track.title}...');
                  final resolved = await ref
                          .read(musicRepositoryProvider)
                          .resolvePlayableTrack(track) ??
                      track;
                  await ref
                      .read(libraryRepositoryProvider)
                      .downloadTrack(resolved);
                  if (context.mounted) {
                    showLumenToast(context, 'Saved for offline playback');
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: iconColor.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: iconColor, size: 20),
      ),
      title: Text(
        label,
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
      onTap: onTap,
    );
  }
}

/// Circular YouTube Music profile avatar with cached network image, gradient
/// initial/person fallback, hairline border, and optional emerald online badge.
class LumenAccountAvatar extends StatelessWidget {
  const LumenAccountAvatar({
    super.key,
    required this.avatarUrl,
    required this.displayName,
    required this.isSignedIn,
    this.size = 40,
    this.showOnlineBadge = false,
  });

  final String avatarUrl;
  final String displayName;
  final bool isSignedIn;
  final double size;
  final bool showOnlineBadge;

  @override
  Widget build(BuildContext context) {
    final trimmedName = displayName.trim();
    final initial = isSignedIn && trimmedName.isNotEmpty
        ? trimmedName.characters.first.toUpperCase()
        : '';

    final Widget fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: isSignedIn
            ? LumenColors.lumenGradient
            : LinearGradient(
                colors: [
                  Colors.white.withValues(alpha: 0.14),
                  Colors.white.withValues(alpha: 0.06),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
      ),
      alignment: Alignment.center,
      child: initial.isNotEmpty
          ? Text(
              initial,
              style: TextStyle(
                fontSize: size * 0.4,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            )
          : Icon(
              Icons.person_rounded,
              color: isSignedIn ? Colors.white : LumenColors.textSecondary,
              size: size * 0.52,
            ),
    );

    final Widget avatar = avatarUrl.isEmpty
        ? fallback
        : ClipOval(
            child: CachedNetworkImage(
              imageUrl: avatarUrl,
              width: size,
              height: size,
              fit: BoxFit.cover,
              placeholder: (_, _) => fallback,
              errorWidget: (_, _, _) => fallback,
            ),
          );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: Colors.white.withValues(alpha: isSignedIn ? 0.25 : 0.14),
              width: 0.8,
            ),
            boxShadow: isSignedIn
                ? [
                    BoxShadow(
                      color: LumenColors.accent.withValues(alpha: 0.30),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: avatar,
        ),
        if (isSignedIn && showOnlineBadge)
          Positioned(
            right: -1,
            bottom: -1,
            child: Container(
              width: size * 0.30,
              height: size * 0.30,
              decoration: BoxDecoration(
                color: LumenColors.emerald,
                shape: BoxShape.circle,
                border: Border.all(color: LumenColors.obsidian, width: 2),
              ),
            ),
          ),
      ],
    );
  }
}

/// Compact signed-in profile bar displaying the user's YouTube Music profile
/// picture, username, and `@handle` across Home and Library screens.
class SignedInAccountBar extends StatelessWidget {
  const SignedInAccountBar({
    super.key,
    required this.avatarUrl,
    required this.displayName,
    this.handle = '',
    this.onTap,
  });

  final String avatarUrl;
  final String displayName;
  final String handle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final name =
        displayName.trim().isNotEmpty ? displayName.trim() : 'YouTube Music';
    final subtitle =
        handle.trim().isNotEmpty ? handle.trim() : 'YouTube Music connected';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              colors: [
                LumenColors.surfaceElevated.withValues(alpha: 0.92),
                LumenColors.surface.withValues(alpha: 0.88),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.10),
              width: 0.8,
            ),
          ),
          child: Row(
            children: [
              LumenAccountAvatar(
                avatarUrl: avatarUrl,
                displayName: name,
                isSignedIn: true,
                size: 42,
                showOnlineBadge: true,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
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
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: LumenColors.emerald.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: LumenColors.emerald.withValues(alpha: 0.32),
                  ),
                ),
                child: const Text(
                  'Signed in',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: LumenColors.emerald,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: LumenColors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void showLumenToast(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.black,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        backgroundColor: Colors.white,
        behavior: SnackBarBehavior.floating,
        shape: const StadiumBorder(),
        duration: const Duration(seconds: 2),
        margin: const EdgeInsets.fromLTRB(48, 0, 48, 148),
      ),
    );
}
