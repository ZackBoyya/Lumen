import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories/repository_providers.dart';
import '../../features/home/home_screen.dart';
import '../../features/library/library_screen.dart';
import '../../features/player/floating_mini_player.dart';
import '../../features/player/now_playing_screen.dart';
import '../../features/player/queue_bottom_sheet.dart';
import '../../features/player/stats_for_nerds_modal.dart';
import '../../features/player/synced_lyrics_view.dart';
import '../../features/search/search_screen.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_widgets.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/home',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return LumenShellScaffold(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/explore',
                builder: (context, state) => const ExploreScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/library',
                builder: (context, state) => const LibraryScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
});

class LumenShellScaffold extends ConsumerWidget {
  const LumenShellScaffold({
    super.key,
    required this.navigationShell,
    this.lyricsBuilder,
    this.queueBuilder,
    this.onOpenStatsModal,
  });

  final StatefulNavigationShell navigationShell;
  final WidgetBuilder? lyricsBuilder;
  final WidgetBuilder? queueBuilder;
  final VoidCallback? onOpenStatsModal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    ref.listen<String?>(playbackErrorProvider, (_, message) {
      if (message != null && message.isNotEmpty) {
        showLumenToast(context, message);
      }
    });

    return Scaffold(
      backgroundColor: LumenColors.obsidian,
      body: Stack(
        children: [
          // Subtle Lumen neon ambient glow matching the app icon
          Positioned(
            top: -120,
            left: -80,
            child: IgnorePointer(
              child: Container(
                width: 340,
                height: 340,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      LumenColors.cyan.withValues(alpha: 0.14),
                      LumenColors.violet.withValues(alpha: 0.06),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: -60,
            right: -100,
            child: IgnorePointer(
              child: Container(
                width: 300,
                height: 300,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      LumenColors.accent.withValues(alpha: 0.13),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          SafeArea(
            bottom: false,
            child: navigationShell,
          ),

          // Floating Frosted-Glass Mini-Player
          Positioned(
            left: 14,
            right: 14,
            bottom: 86 + bottomInset,
            child: const FloatingMiniPlayer(),
          ),

          // Translucent Floating Pill Bottom Tab Bar
          Positioned(
            left: 14,
            right: 14,
            bottom: 12 + bottomInset,
            child: GlassContainer(
              borderRadius: BorderRadius.circular(32),
              blurSigma: 30,
              color: LumenColors.glassBarFill,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.10),
                width: 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.50),
                  blurRadius: 28,
                  offset: const Offset(0, 10),
                ),
              ],
              child: SizedBox(
                height: 62,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _NavBarItem(
                      icon: Icons.home_rounded,
                      label: 'Home',
                      selected: navigationShell.currentIndex == 0,
                      onTap: () => navigationShell.goBranch(0),
                    ),
                    _NavBarItem(
                      icon: Icons.explore_rounded,
                      label: 'Explore',
                      selected: navigationShell.currentIndex == 1,
                      onTap: () => navigationShell.goBranch(1),
                    ),
                    _NavBarItem(
                      icon: Icons.library_music_rounded,
                      label: 'Library',
                      selected: navigationShell.currentIndex == 2,
                      onTap: () => navigationShell.goBranch(2),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Expandable Full-Screen Now Playing Sheet
          NowPlayingScreen(
            lyricsBuilder: lyricsBuilder ?? (_) => const SyncedLyricsView(),
            queueBuilder: queueBuilder ?? (_) => const QueueBottomSheet(),
            onOpenStatsModal:
                onOpenStatsModal ?? () => StatsForNerdsModal.show(context),
          ),
        ],
      ),
    );
  }
}

class _NavBarItem extends StatelessWidget {
  const _NavBarItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? LumenColors.accent : LumenColors.textSecondary;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 90,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
