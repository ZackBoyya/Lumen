import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palette_generator/palette_generator.dart';

import '../../data/repositories/repository_providers.dart';
import '../../player/player_providers.dart';

class ArtworkPalette {
  const ArtworkPalette({
    required this.primary,
    required this.secondary,
    required this.tertiary,
  });

  final Color primary;
  final Color secondary;
  final Color tertiary;

  static const fallback = ArtworkPalette(
    primary: Color(0xFFFF2E93),
    secondary: Color(0xFF7C3AED),
    tertiary: Color(0xFF22D3EE),
  );
}

final artworkPaletteProvider = FutureProvider<ArtworkPalette>((ref) async {
  final track = ref.watch(resolvingTrackProvider) ??
      ref.watch(currentTrackProvider).valueOrNull;
  if (track == null || track.artworkUrl.isEmpty) {
    return ArtworkPalette.fallback;
  }

  try {
    final generator = await PaletteGenerator.fromImageProvider(
      CachedNetworkImageProvider(track.artworkUrl),
      size: const Size(120, 120),
      maximumColorCount: 12,
    );

    final primary = generator.vibrantColor?.color ??
        generator.dominantColor?.color ??
        ArtworkPalette.fallback.primary;
    final secondary = generator.darkVibrantColor?.color ??
        generator.mutedColor?.color ??
        ArtworkPalette.fallback.secondary;
    final tertiary = generator.darkMutedColor?.color ??
        generator.lightVibrantColor?.color ??
        ArtworkPalette.fallback.tertiary;

    return ArtworkPalette(
      primary: primary,
      secondary: secondary,
      tertiary: tertiary,
    );
  } catch (_) {
    return ArtworkPalette.fallback;
  }
});
