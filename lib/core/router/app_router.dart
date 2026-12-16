import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/innertube/ytm_auth_service.dart';
import '../../data/repositories/repository_providers.dart';
import '../../features/auth/ytm_login_sheet.dart';
import '../../features/home/home_screen.dart';
import '../../features/library/library_screen.dart';
import '../../features/player/floating_mini_player.dart';
import '../../features/player/now_playing_screen.dart';
import '../../features/player/queue_bottom_sheet.dart';
import '../../features/player/stats_for_nerds_modal.dart';
import '../../features/player/synced_lyrics_view.dart';
import '../../features/search/search_screen.dart';
import '../theme/app_theme.dart';
import '../update/app_update_dialog.dart';
import '../update/app_update_service.dart';
import '../widgets/floating_bottom_bar.dart';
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

class LumenShellScaffold extends ConsumerStatefulWidget {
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
  ConsumerState<LumenShellScaffold> createState() => _LumenShellScaffoldState();
}

class _LumenShellScaffoldState extends ConsumerState<LumenShellScaffold> {
  bool _checkedUpdate = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkForAppUpdate();
      _refreshAccountProfileIfNeeded();
    });
  }

  Future<void> _refreshAccountProfileIfNeeded() async {
    if (!mounted) return;
    var auth = ref.read(ytmAuthProvider);
    if (!auth.isSignedIn) return;

    // Upgrade legacy document.cookie sessions to include HttpOnly cookies
    // from Android's WebView CookieManager so personalized Home works.
    if (!YtmWebCookieBridge.hasFullAuthCookies(auth.cookie)) {
      final nativeCookies = await YtmWebCookieBridge.readFullYouTubeCookies();
      if (nativeCookies.isNotEmpty &&
          YtmAuthNotifier.extractSapisid(nativeCookies).isNotEmpty &&
          YtmWebCookieBridge.hasFullAuthCookies(nativeCookies)) {
        await ref.read(ytmAuthProvider.notifier).saveCookie(nativeCookies);
        auth = ref.read(ytmAuthProvider);
      }
    }

    if (auth.avatarUrl.isEmpty ||
        auth.accountName.isEmpty ||
        auth.accountName == 'YouTube Music' ||
        auth.accountHandle.isEmpty) {
      await ref.read(ytmSyncControllerProvider).refreshAccountProfile();
    }
  }

  Future<void> _checkForAppUpdate() async {
    if (_checkedUpdate || !mounted) return;
    _checkedUpdate = true;
    final service = ref.read(appUpdateServiceProvider);
    final update = await service.checkForUpdate();
    if (!mounted || update == null) return;
    await AppUpdateDialog.show(
      context,
      update,
      onOpenUrl: service.openDownloadUrl,
    );
  }

  @override
  Widget build(BuildContext context) {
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
            child: widget.navigationShell,
          ),

          // Floating Frosted-Glass Mini-Player
          Positioned(
            left: 14,
            right: 14,
            bottom: 84 + bottomInset,
            child: const FloatingMiniPlayer(),
          ),

          // Translucent Floating Pill Bottom Tab Bar (BitChord gutter & capsule)
          Positioned(
            left: 19,
            right: 19,
            bottom: 12 + bottomInset,
            child: FloatingBottomBar(
              tabs: const [
                BottomNavTab(label: 'Home', icon: Icons.home_rounded),
                BottomNavTab(label: 'Explore', icon: Icons.explore_rounded),
                BottomNavTab(
                    label: 'Library', icon: Icons.library_music_rounded),
              ],
              selectedIndex: widget.navigationShell.currentIndex,
              onTabSelected: (idx) => widget.navigationShell.goBranch(idx),
            ),
          ),

          // Expandable Full-Screen Now Playing Sheet
          NowPlayingScreen(
            lyricsBuilder: widget.lyricsBuilder ?? (_) => const SyncedLyricsView(),
            queueBuilder: widget.queueBuilder ?? (_) => const QueueBottomSheet(),
            onOpenStatsModal:
                widget.onOpenStatsModal ?? () => StatsForNerdsModal.show(context),
          ),
        ],
      ),
    );
  }
}
