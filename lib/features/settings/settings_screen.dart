import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/glass_widgets.dart';
import '../../data/innertube/ytm_auth_service.dart';
import '../../data/local/settings_service.dart';
import '../../data/repositories/repository_providers.dart';
import '../../player/player_providers.dart';
import '../auth/ytm_login_sheet.dart';
import '../player/stats_for_nerds_modal.dart';

/// BitChord-modeled Settings & Profile screen styled in Lumen's neon obsidian theme.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(builder: (_) => const SettingsScreen()),
    );
  }

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  static const _speeds = [0.75, 1.0, 1.25, 1.5, 2.0];

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      final auth = ref.read(ytmAuthProvider);
      if (auth.isSignedIn &&
          (auth.avatarUrl.isEmpty || auth.accountHandle.isEmpty)) {
        ref.read(ytmSyncControllerProvider).refreshAccountProfile();
      }
    });
  }

  Future<void> _syncLibrary() async {
    final res = await ref.read(ytmSyncControllerProvider).syncLibrary();
    if (!mounted) return;
    showLumenToast(
      context,
      'Synced ${res.likedCount} liked songs & ${res.playlistCount} playlists',
    );
  }

  Future<void> _signOut() async {
    try {
      await WebViewCookieManager().clearCookies();
    } catch (_) {}
    await ref.read(ytmAuthProvider.notifier).signOut();
    ref.invalidate(homeFeedProvider);
    if (!mounted) return;
    showLumenToast(context, 'Signed out of YouTube Music');
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(ytmAuthProvider);
    final settings = ref.watch(settingsProvider);
    final settingsNotifier = ref.read(settingsProvider.notifier);
    final handler = ref.read(audioHandlerProvider);

    final likedCount = ref.watch(likedTracksProvider).valueOrNull?.length ?? 0;
    final downloadCount =
        ref.watch(downloadedTracksProvider).valueOrNull?.length ?? 0;
    final historyCount = ref.watch(playHistoryProvider).valueOrNull?.length ?? 0;
    final playlistCount = ref.watch(playlistsProvider).valueOrNull?.length ?? 0;

    return Scaffold(
      backgroundColor: LumenColors.obsidian,
      body: Stack(
        children: [
          Positioned(
            top: -110,
            right: -90,
            child: IgnorePointer(
              child: Container(
                width: 300,
                height: 300,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      LumenColors.violet.withValues(alpha: 0.16),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: CustomScrollView(
              slivers: [
                SliverAppBar(
                  backgroundColor: Colors.transparent,
                  elevation: 0,
                  pinned: true,
                  leading: IconButton(
                    icon: const Icon(
                      Icons.arrow_back_ios_new_rounded,
                      size: 20,
                      color: Colors.white,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  title: const Text(
                    'Settings',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                      color: Colors.white,
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      _SettingsGroup(
                        header: 'ACCOUNT',
                        footer: auth.isSignedIn
                            ? 'Signed-in sessions sync Liked Songs, playlists, and personalized YouTube Music recommendations.'
                            : 'Sign in with your YouTube Music account to personalize Home and sync your library.',
                        children: [
                          _AccountProfileCard(
                            auth: auth,
                            onTap: () => YtmLoginSheet.show(context),
                          ),
                          if (auth.isSignedIn) ...[
                            const _RowDivider(),
                            _SettingsRow(
                              icon: Icons.sync_rounded,
                              iconColor: LumenColors.cyan,
                              title: 'Sync Library Now',
                              subtitle: auth.isSyncing
                                  ? 'Updating liked songs & playlists...'
                                  : 'Pull latest Liked Songs & playlists',
                              trailing: auth.isSyncing
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: LumenColors.cyan,
                                      ),
                                    )
                                  : null,
                              onTap: auth.isSyncing ? null : _syncLibrary,
                            ),
                            const _RowDivider(),
                            _SettingsRow(
                              icon: Icons.manage_accounts_rounded,
                              iconColor: LumenColors.violet,
                              title: 'Manage Account',
                              subtitle: auth.accountHandle.isNotEmpty
                                  ? auth.accountHandle
                                  : 'View cookies or switch session',
                              onTap: () => YtmLoginSheet.show(context),
                            ),
                            const _FullWidthDivider(),
                            _DestructiveRow(
                              icon: Icons.logout_rounded,
                              label: 'Sign Out',
                              onTap: _signOut,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 24),
                      _SettingsGroup(
                        header: 'AUDIO & PLAYBACK',
                        children: [
                          _SettingsRow(
                            icon: Icons.graphic_eq_rounded,
                            iconColor: LumenColors.accent,
                            title: 'High-Quality Opus Stream',
                            subtitle: 'Prefer 251/Opus streams when available',
                            trailing: Switch.adaptive(
                              value: settings.preferOpusHighQuality,
                              activeThumbColor: Colors.white,
                              activeTrackColor: LumenColors.accent,
                              onChanged: (v) =>
                                  settingsNotifier.setPreferOpusHighQuality(v),
                            ),
                            onTap: () => settingsNotifier.setPreferOpusHighQuality(
                              !settings.preferOpusHighQuality,
                            ),
                          ),
                          const _RowDivider(),
                          _SettingsRow(
                            icon: Icons.all_inclusive_rounded,
                            iconColor: LumenColors.cyan,
                            title: 'Gapless Playback',
                            subtitle: 'Seamless transition between queued tracks',
                            trailing: Switch.adaptive(
                              value: settings.gaplessEnabled,
                              activeThumbColor: Colors.white,
                              activeTrackColor: LumenColors.cyan,
                              onChanged: (v) {
                                settingsNotifier.setGapless(v);
                                handler.setGaplessEnabled(v);
                              },
                            ),
                            onTap: () {
                              final next = !settings.gaplessEnabled;
                              settingsNotifier.setGapless(next);
                              handler.setGaplessEnabled(next);
                            },
                          ),
                          const _RowDivider(),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    _IconBadge(
                                      icon: Icons.blur_linear_rounded,
                                      color: LumenColors.violet,
                                    ),
                                    const SizedBox(width: 14),
                                    const Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Crossfade',
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.white,
                                            ),
                                          ),
                                          SizedBox(height: 2),
                                          Text(
                                            'Smoothly blend track transitions',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: LumenColors.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      settings.crossfadeSeconds == 0
                                          ? 'Off'
                                          : '${settings.crossfadeSeconds}s',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: LumenColors.violet,
                                      ),
                                    ),
                                  ],
                                ),
                                SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    activeTrackColor: LumenColors.violet,
                                    inactiveTrackColor:
                                        Colors.white.withValues(alpha: 0.12),
                                    thumbColor: Colors.white,
                                    overlayColor: LumenColors.violet
                                        .withValues(alpha: 0.2),
                                  ),
                                  child: Slider(
                                    value: settings.crossfadeSeconds.toDouble(),
                                    min: 0,
                                    max: 12,
                                    divisions: 12,
                                    onChanged: (v) {
                                      final sec = v.round();
                                      settingsNotifier.setCrossfadeSeconds(sec);
                                      handler.setCrossfadeSeconds(sec);
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const _RowDivider(),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    _IconBadge(
                                      icon: Icons.speed_rounded,
                                      color: LumenColors.emerald,
                                    ),
                                    const SizedBox(width: 14),
                                    const Expanded(
                                      child: Text(
                                        'Playback Speed',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      '${_formatSpeed(settings.playbackSpeed)}x',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: LumenColors.emerald,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: _speeds.map((spd) {
                                    final selected =
                                        (settings.playbackSpeed - spd).abs() <
                                            0.01;
                                    return ChoiceChip(
                                      label: Text('${_formatSpeed(spd)}x'),
                                      selected: selected,
                                      selectedColor: LumenColors.accent,
                                      backgroundColor:
                                          Colors.white.withValues(alpha: 0.06),
                                      side: BorderSide(
                                        color: selected
                                            ? LumenColors.accent
                                            : Colors.white
                                                .withValues(alpha: 0.10),
                                      ),
                                      labelStyle: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: selected
                                            ? Colors.white
                                            : LumenColors.textSecondary,
                                      ),
                                      onSelected: (_) {
                                        settingsNotifier.setPlaybackSpeed(spd);
                                        handler.setSpeed(spd);
                                      },
                                    );
                                  }).toList(),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      _SettingsGroup(
                        header: 'LIBRARY & STORAGE',
                        children: [
                          _SettingsRow(
                            icon: Icons.library_music_rounded,
                            iconColor: LumenColors.amber,
                            title: 'Synced Library Overview',
                            subtitle:
                                '$likedCount liked • $playlistCount playlists • $downloadCount offline • $historyCount history',
                            showChevron: false,
                          ),
                          const _RowDivider(),
                          _SettingsRow(
                            icon: Icons.delete_sweep_rounded,
                            iconColor: LumenColors.accent,
                            title: 'Clear Stream Cache',
                            subtitle:
                                'Reset resolved playback URLs for fresh fetching',
                            onTap: () {
                              ref.read(streamResolverProvider).onSessionChanged();
                              showLumenToast(context, 'Stream cache cleared');
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      _SettingsGroup(
                        header: 'DIAGNOSTICS & ABOUT',
                        children: [
                          _SettingsRow(
                            icon: Icons.analytics_outlined,
                            iconColor: LumenColors.cyan,
                            title: 'Stats for Nerds',
                            subtitle: 'Inspect active stream, codec & buffer',
                            onTap: () => StatsForNerdsModal.show(context),
                          ),
                          const _RowDivider(),
                          _SettingsRow(
                            icon: Icons.bolt_rounded,
                            iconColor: LumenColors.accent,
                            title: AppConfig.appName,
                            subtitle: 'Neon Obsidian Audio Engine',
                            value: AppConfig.versionTag,
                            showChevron: false,
                          ),
                        ],
                      ),
                    ]),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _formatSpeed(double speed) {
    final text = speed.toStringAsFixed(2);
    return text.replaceFirst(RegExp(r'\.?0+$'), '');
  }
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({
    this.header,
    this.footer,
    required this.children,
  });

  final String? header;
  final String? footer;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (header != null)
          Padding(
            padding: const EdgeInsets.only(left: 6, bottom: 8),
            child: Text(
              header!,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.1,
                color: LumenColors.textSecondary,
              ),
            ),
          ),
        Container(
          decoration: BoxDecoration(
            color: LumenColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.08),
              width: 0.8,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: children,
          ),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
            child: Text(
              footer!,
              style: const TextStyle(
                fontSize: 12,
                color: LumenColors.textMuted,
                height: 1.35,
              ),
            ),
          ),
      ],
    );
  }
}

class _AccountProfileCard extends StatelessWidget {
  const _AccountProfileCard({
    required this.auth,
    required this.onTap,
  });

  final YtmAuthState auth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = auth.isSignedIn
        ? (auth.accountName.isNotEmpty ? auth.accountName : 'YouTube Music')
        : 'Not signed in';
    final subtitle = auth.isSignedIn
        ? (auth.accountHandle.isNotEmpty
            ? auth.accountHandle
            : 'YouTube Music account')
        : 'Tap to sign in with Google';

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            LumenAccountAvatar(
              avatarUrl: auth.avatarUrl,
              displayName: auth.accountName,
              isSignedIn: auth.isSignedIn,
              size: 52,
              showOnlineBadge: true,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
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
                      fontSize: 13,
                      color: LumenColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (auth.isSignedIn)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: LumenColors.emerald.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: LumenColors.emerald.withValues(alpha: 0.35),
                  ),
                ),
                child: const Text(
                  'Signed in',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: LumenColors.emerald,
                  ),
                ),
              )
            else
              const Icon(
                Icons.chevron_right_rounded,
                color: LumenColors.textSecondary,
              ),
          ],
        ),
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.iconColor,
    required this.title,
    this.subtitle,
    this.value,
    this.trailing,
    this.onTap,
    this.showChevron = true,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            _IconBadge(icon: icon, color: iconColor),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: LumenColors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 10),
              trailing!,
            ] else ...[
              if (value != null && value!.isNotEmpty) ...[
                const SizedBox(width: 10),
                Text(
                  value!,
                  style: const TextStyle(
                    fontSize: 13,
                    color: LumenColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (showChevron && onTap != null) ...[
                const SizedBox(width: 4),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: LumenColors.textMuted,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _DestructiveRow extends StatelessWidget {
  const _DestructiveRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const destructive = Color(0xFFFF5A6E);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: destructive),
            const SizedBox(width: 8),
            Text(
              label,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: destructive,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IconBadge extends StatelessWidget {
  const _IconBadge({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, size: 18, color: color),
    );
  }
}

class _RowDivider extends StatelessWidget {
  const _RowDivider();

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      thickness: 0.5,
      indent: 64,
      color: Colors.white.withValues(alpha: 0.08),
    );
  }
}

class _FullWidthDivider extends StatelessWidget {
  const _FullWidthDivider();

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      thickness: 0.5,
      color: Colors.white.withValues(alpha: 0.08),
    );
  }
}
