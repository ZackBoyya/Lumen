import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/update/app_update_dialog.dart';
import '../../core/update/app_update_service.dart';
import '../../core/widgets/glass_widgets.dart';
import '../../data/innertube/ytm_auth_service.dart';
import '../../data/local/settings_service.dart';
import '../../data/repositories/repository_providers.dart';
import '../../player/audio_player_handler.dart';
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
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  bool _checkingUpdate = false;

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

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _matches(String keywords) {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    return keywords.toLowerCase().contains(q);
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

  Future<void> _showChoiceSheet<T>({
    required String title,
    required String subtitle,
    required List<({T value, String label, String? description})> options,
    required T currentValue,
    required Future<void> Function(T selected) onSelected,
  }) async {
    final chosen = await showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.6),
      builder: (sheetCtx) => GlassContainer(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        blurSigma: 30,
        color: LumenColors.modalSurface.withValues(alpha: 0.95),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 12,
                  color: LumenColors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: options.map((item) {
                    final selected = item.value == currentValue;
                    return ListTile(
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 6),
                      title: Text(
                        item.label,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected ? LumenColors.accent : Colors.white,
                        ),
                      ),
                      subtitle: item.description != null
                          ? Text(
                              item.description!,
                              style: const TextStyle(
                                fontSize: 12,
                                color: LumenColors.textSecondary,
                              ),
                            )
                          : null,
                      trailing: selected
                          ? const Icon(
                              Icons.check_rounded,
                              color: LumenColors.accent,
                            )
                          : null,
                      onTap: () => Navigator.of(sheetCtx).pop(item.value),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    await onSelected(chosen);
  }

  Future<void> _showRegionPicker(AudioSettingsState settings) async {
    await _showChoiceSheet<String>(
      title: 'Content Region',
      subtitle: 'Controls regional recommendations & charts when signed out',
      options: SettingsNotifier.supportedRegions
          .map((e) => (value: e.code, label: e.label, description: null))
          .toList(),
      currentValue: settings.contentRegion,
      onSelected: (chosen) async {
        await ref.read(settingsProvider.notifier).setContentRegion(chosen);
        ref.invalidate(homeFeedProvider);
        ref.invalidate(exploreFeedProvider);
        if (!mounted) return;
        showLumenToast(
          context,
          'Content region updated to ${_lookupLabel(SettingsNotifier.supportedRegions, chosen)}',
        );
      },
    );
  }

  Future<void> _showLanguagePicker(AudioSettingsState settings) async {
    await _showChoiceSheet<String>(
      title: 'Content Language',
      subtitle: 'Preferred language for titles, mixes, and charts',
      options: SettingsNotifier.supportedLanguages
          .map((e) => (value: e.code, label: e.label, description: null))
          .toList(),
      currentValue: settings.contentLanguage,
      onSelected: (chosen) async {
        await ref.read(settingsProvider.notifier).setContentLanguage(chosen);
        ref.invalidate(homeFeedProvider);
        ref.invalidate(exploreFeedProvider);
        if (!mounted) return;
        showLumenToast(
          context,
          'Content language set to ${_lookupLabel(SettingsNotifier.supportedLanguages, chosen)}',
        );
      },
    );
  }

  Future<void> _showStreamQualityPicker(AudioSettingsState settings) async {
    await _showChoiceSheet<StreamQuality>(
      title: 'Streaming Quality',
      subtitle: 'Set target audio bitrate ceiling for streaming',
      options: StreamQuality.values
          .map(
            (q) => (
              value: q,
              label: q.label,
              description: q.subtitle,
            ),
          )
          .toList(),
      currentValue: settings.streamQuality,
      onSelected: (chosen) async {
        await ref.read(settingsProvider.notifier).setStreamQuality(chosen);
        ref.read(streamResolverProvider).onSessionChanged();
        if (!mounted) return;
        showLumenToast(context, 'Streaming quality set to ${chosen.label}');
      },
    );
  }

  Future<void> _showSleepTimerPicker(AudioPlayerHandler handler) async {
    await _showChoiceSheet<int>(
      title: 'Sleep Timer',
      subtitle: 'Automatically pause playback after a duration',
      options: const [
        (value: 0, label: 'Off', description: 'Cancel active sleep timer'),
        (value: 15, label: '15 minutes', description: 'Short wind-down'),
        (value: 30, label: '30 minutes', description: 'Half-hour session'),
        (value: 45, label: '45 minutes', description: 'Full album length'),
        (value: 60, label: '60 minutes', description: 'One hour'),
      ],
      currentValue: 0,
      onSelected: (minutes) async {
        if (minutes <= 0) {
          handler.cancelSleepTimer();
          if (mounted) showLumenToast(context, 'Sleep timer turned off');
        } else {
          handler.startSleepTimer(Duration(minutes: minutes));
          if (mounted) {
            showLumenToast(context, 'Sleep timer set for $minutes minutes');
          }
        }
      },
    );
  }

  Future<void> _confirmClearHistory() async {
    final confirm = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => AlertDialog(
        backgroundColor: LumenColors.modalSurface,
        title: const Text('Clear Play History?'),
        content: const Text(
          'This removes your listening history from Recents and Library.',
          style: TextStyle(color: LumenColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFF5A6E),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await ref.read(databaseProvider).clearHistory();
    if (!mounted) return;
    showLumenToast(context, 'Play history cleared');
  }

  static String _lookupLabel(
    List<({String code, String label})> items,
    String code,
  ) {
    for (final item in items) {
      if (item.code == code) return item.label;
    }
    return code;
  }

  Future<void> _checkForUpdates() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    try {
      final service = ref.read(appUpdateServiceProvider);
      final update = await service.checkForUpdate();
      if (!mounted) return;
      if (update != null) {
        await AppUpdateDialog.show(
          context,
          update,
          onOpenUrl: service.openDownloadUrl,
        );
      } else {
        showLumenToast(context, 'You are on the latest version');
      }
    } finally {
      if (mounted) {
        setState(() => _checkingUpdate = false);
      }
    }
  }

  List<Widget> _withDividers(List<Widget> rows) {
    final spaced = <Widget>[];
    for (var i = 0; i < rows.length; i++) {
      if (i > 0) spaced.add(const _RowDivider());
      spaced.add(rows[i]);
    }
    return spaced;
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(ytmAuthProvider);
    final settings = ref.watch(settingsProvider);
    final settingsNotifier = ref.read(settingsProvider.notifier);
    final handler = ref.read(audioHandlerProvider);
    final sleepRemaining = ref.watch(sleepTimerProvider).valueOrNull;

    final likedCount = ref.watch(likedTracksProvider).valueOrNull?.length ?? 0;
    final downloadCount =
        ref.watch(downloadedTracksProvider).valueOrNull?.length ?? 0;
    final historyCount = ref.watch(playHistoryProvider).valueOrNull?.length ?? 0;
    final playlistCount = ref.watch(playlistsProvider).valueOrNull?.length ?? 0;

    final accountRows = <Widget>[
      if (_matches('account sign in profile youtube music google'))
        _AccountProfileCard(
          auth: auth,
          onTap: () => YtmLoginSheet.show(context),
        ),
      if (auth.isSignedIn && _matches('sync library liked playlists')) ...[
        if (_matches('account sign in profile youtube music google'))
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
      ],
      if (auth.isSignedIn && _matches('manage account cookies session')) ...[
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
      ],
      if (auth.isSignedIn && _matches('sign out logout disconnect')) ...[
        const _FullWidthDivider(),
        _DestructiveRow(
          icon: Icons.logout_rounded,
          label: 'Sign Out',
          onTap: _signOut,
        ),
      ],
    ];

    final qualityRows = _withDividers([
      if (_matches('streaming audio quality bitrate high balanced data saver'))
        _SettingsRow(
          icon: Icons.high_quality_rounded,
          iconColor: LumenColors.cyan,
          title: 'Streaming Quality',
          subtitle: settings.streamQuality.subtitle,
          value: settings.streamQuality.label,
          onTap: () => _showStreamQualityPicker(settings),
        ),
      if (_matches('high quality opus stream codec 251 audio'))
        _SettingsRow(
          icon: Icons.graphic_eq_rounded,
          iconColor: LumenColors.accent,
          title: 'High-Quality Opus Stream',
          subtitle: 'Prefer 251/Opus streams when available',
          trailing: Switch.adaptive(
            value: settings.preferOpusHighQuality,
            activeThumbColor: Colors.white,
            activeTrackColor: LumenColors.accent,
            onChanged: (v) => settingsNotifier.setPreferOpusHighQuality(v),
          ),
          onTap: () => settingsNotifier.setPreferOpusHighQuality(
            !settings.preferOpusHighQuality,
          ),
        ),
    ]);

    final playbackRows = _withDividers([
      if (_matches('gapless playback seamless transitions'))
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
      if (_matches('skip silence trim quiet gaps'))
        _SettingsRow(
          icon: Icons.fast_forward_rounded,
          iconColor: LumenColors.emerald,
          title: 'Skip Silence',
          subtitle: 'Automatically trim silent parts between audio',
          trailing: Switch.adaptive(
            value: settings.skipSilenceEnabled,
            activeThumbColor: Colors.white,
            activeTrackColor: LumenColors.emerald,
            onChanged: (v) {
              settingsNotifier.setSkipSilenceEnabled(v);
              handler.setSkipSilenceEnabled(v);
            },
          ),
          onTap: () {
            final next = !settings.skipSilenceEnabled;
            settingsNotifier.setSkipSilenceEnabled(next);
            handler.setSkipSilenceEnabled(next);
          },
        ),
      if (_matches('volume loudness normalization gain replaygain'))
        _SettingsRow(
          icon: Icons.volume_up_rounded,
          iconColor: LumenColors.amber,
          title: 'Volume Normalization',
          subtitle: 'Keep output loudness balanced across tracks',
          trailing: Switch.adaptive(
            value: settings.loudnessNormalization,
            activeThumbColor: Colors.white,
            activeTrackColor: LumenColors.amber,
            onChanged: (v) {
              settingsNotifier.setLoudnessNormalization(v);
              handler.setLoudnessNormalization(v);
            },
          ),
          onTap: () {
            final next = !settings.loudnessNormalization;
            settingsNotifier.setLoudnessNormalization(next);
            handler.setLoudnessNormalization(next);
          },
        ),
      if (_matches('auto play radio up next queue recommendations'))
        _SettingsRow(
          icon: Icons.radio_rounded,
          iconColor: LumenColors.accent,
          title: 'Auto-Play Radio',
          subtitle: 'Continue with similar songs when the queue ends',
          trailing: Switch.adaptive(
            value: settings.autoPlayRadio,
            activeThumbColor: Colors.white,
            activeTrackColor: LumenColors.accent,
            onChanged: (v) => settingsNotifier.setAutoPlayRadio(v),
          ),
          onTap: () =>
              settingsNotifier.setAutoPlayRadio(!settings.autoPlayRadio),
        ),
      if (_matches('sleep timer pause countdown'))
        _SettingsRow(
          icon: Icons.bedtime_rounded,
          iconColor: LumenColors.violet,
          title: 'Sleep Timer',
          subtitle: sleepRemaining != null
              ? 'Pauses playback in ${sleepRemaining.inMinutes + 1}m'
              : 'Pause playback automatically after timer',
          value: sleepRemaining != null
              ? '${sleepRemaining.inMinutes}m left'
              : 'Off',
          onTap: () => _showSleepTimerPicker(handler),
        ),
      if (_matches('crossfade fade transition seconds'))
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const _IconBadge(
                    icon: Icons.blur_linear_rounded,
                    color: LumenColors.violet,
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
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
                  inactiveTrackColor: Colors.white.withValues(alpha: 0.12),
                  thumbColor: Colors.white,
                  overlayColor: LumenColors.violet.withValues(alpha: 0.2),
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
      if (_matches('playback speed tempo rate'))
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const _IconBadge(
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
                      (settings.playbackSpeed - spd).abs() < 0.01;
                  return ChoiceChip(
                    label: Text('${_formatSpeed(spd)}x'),
                    selected: selected,
                    selectedColor: LumenColors.accent,
                    backgroundColor: Colors.white.withValues(alpha: 0.06),
                    side: BorderSide(
                      color: selected
                          ? LumenColors.accent
                          : Colors.white.withValues(alpha: 0.10),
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
    ]);

    final contentRows = _withDividers([
      if (_matches('content region country charts recommendations'))
        _SettingsRow(
          icon: Icons.public_rounded,
          iconColor: LumenColors.cyan,
          title: 'Content Region',
          subtitle: 'Recommendations & charts region',
          value: settings.contentRegion == 'AUTO'
              ? 'Auto (${settings.effectiveContentRegion})'
              : settings.contentRegion,
          onTap: () => _showRegionPicker(settings),
        ),
      if (_matches('content language locale'))
        _SettingsRow(
          icon: Icons.translate_rounded,
          iconColor: LumenColors.violet,
          title: 'Content Language',
          subtitle: 'Preferred language for YouTube Music feeds',
          value: _lookupLabel(
            SettingsNotifier.supportedLanguages,
            settings.contentLanguage,
          ),
          onTap: () => _showLanguagePicker(settings),
        ),
    ]);

    final storageDataRows = _withDividers([
      if (_matches('synced library overview stats liked playlists offline history'))
        _SettingsRow(
          icon: Icons.library_music_rounded,
          iconColor: LumenColors.amber,
          title: 'Synced Library Overview',
          subtitle:
              '$likedCount liked • $playlistCount playlists • $downloadCount offline • $historyCount history',
          showChevron: false,
        ),
      if (_matches('clear stream cache reset playback urls'))
        _SettingsRow(
          icon: Icons.delete_sweep_rounded,
          iconColor: LumenColors.accent,
          title: 'Clear Stream Cache',
          subtitle: 'Reset resolved playback URLs for fresh fetching',
          onTap: () {
            ref.read(streamResolverProvider).onSessionChanged();
            showLumenToast(context, 'Stream cache cleared');
          },
        ),
      if (_matches('clear image artwork cache memory'))
        _SettingsRow(
          icon: Icons.image_not_supported_outlined,
          iconColor: LumenColors.cyan,
          title: 'Clear Artwork Cache',
          subtitle: 'Free cached album & cover art from memory',
          onTap: () {
            PaintingBinding.instance.imageCache.clear();
            PaintingBinding.instance.imageCache.clearLiveImages();
            showLumenToast(context, 'Artwork cache cleared');
          },
        ),
      if (_matches('clear play history recents data'))
        _DestructiveRow(
          icon: Icons.history_toggle_off_rounded,
          label: 'Clear Play History',
          onTap: _confirmClearHistory,
        ),
    ]);

    final aboutRows = _withDividers([
      if (_matches('stats for nerds telemetry codec bitrate buffer'))
        _SettingsRow(
          icon: Icons.analytics_outlined,
          iconColor: LumenColors.cyan,
          title: 'Stats for Nerds',
          subtitle: 'Inspect active stream, codec & buffer',
          onTap: () => StatsForNerdsModal.show(context),
        ),
      if (_matches('check for updates github release version'))
        _SettingsRow(
          icon: Icons.system_update_rounded,
          iconColor: LumenColors.emerald,
          title: 'Check for Updates',
          subtitle: _checkingUpdate
              ? 'Checking GitHub Releases...'
              : 'Check for newer ${AppConfig.appName} builds',
          trailing: _checkingUpdate
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: LumenColors.emerald,
                  ),
                )
              : null,
          onTap: _checkingUpdate ? null : _checkForUpdates,
        ),
      if (_matches('lumen version engine about'))
        _SettingsRow(
          icon: Icons.bolt_rounded,
          iconColor: LumenColors.accent,
          title: AppConfig.appName,
          subtitle: 'Neon Obsidian Audio Engine',
          value: ref.watch(installedAppVersionProvider).maybeWhen(
                data: (v) => AppUpdateService.formatInstalledVersion(
                  v.versionName,
                  v.versionCode,
                ),
                orElse: () => AppConfig.versionTag,
              ),
          showChevron: false,
        ),
    ]);

    final sections = <Widget>[
      if (accountRows.isNotEmpty) ...[
        _SettingsGroup(
          header: 'ACCOUNT',
          footer: auth.isSignedIn
              ? 'Signed-in sessions sync Liked Songs, playlists, and personalized YouTube Music recommendations.'
              : 'Sign in with your YouTube Music account to personalize Home and sync your library.',
          children: accountRows,
        ),
        const SizedBox(height: 22),
      ],
      if (qualityRows.isNotEmpty) ...[
        _SettingsGroup(
          header: 'AUDIO QUALITY',
          footer:
              'Lower bitrate targets save mobile data while preserving smooth playback.',
          children: qualityRows,
        ),
        const SizedBox(height: 22),
      ],
      if (playbackRows.isNotEmpty) ...[
        _SettingsGroup(
          header: 'PLAYBACK',
          children: playbackRows,
        ),
        const SizedBox(height: 22),
      ],
      if (contentRows.isNotEmpty) ...[
        _SettingsGroup(
          header: 'CONTENT PREFERENCES',
          children: contentRows,
        ),
        const SizedBox(height: 22),
      ],
      if (storageDataRows.isNotEmpty) ...[
        _SettingsGroup(
          header: 'STORAGE & YOUR DATA',
          children: storageDataRows,
        ),
        const SizedBox(height: 22),
      ],
      if (aboutRows.isNotEmpty)
        _SettingsGroup(
          header: 'DIAGNOSTICS & ABOUT',
          children: aboutRows,
        ),
    ];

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
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                    child: Container(
                      decoration: BoxDecoration(
                        color: LumenColors.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.09),
                          width: 0.8,
                        ),
                      ),
                      child: TextField(
                        controller: _searchController,
                        onChanged: (v) => setState(() => _searchQuery = v),
                        style: const TextStyle(
                          fontSize: 14,
                          color: Colors.white,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Search settings...',
                          hintStyle: const TextStyle(
                            fontSize: 14,
                            color: LumenColors.textSecondary,
                          ),
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            size: 20,
                            color: LumenColors.textSecondary,
                          ),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                    color: LumenColors.textSecondary,
                                  ),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                )
                              : null,
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 40),
                  sliver: sections.isEmpty
                      ? SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 40),
                            child: Center(
                              child: Text(
                                'No settings match "$_searchQuery"',
                                style: const TextStyle(
                                  fontSize: 14,
                                  color: LumenColors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        )
                      : SliverList(
                          delegate: SliverChildListDelegate(sections),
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
      thickness: 0.6,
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
      thickness: 0.6,
      color: Colors.white.withValues(alpha: 0.08),
    );
  }
}
