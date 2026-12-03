import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/glass_widgets.dart';
import '../../data/innertube/ytm_auth_service.dart';
import '../../data/repositories/repository_providers.dart';

/// Bottom sheet for signing in to YouTube Music and syncing Liked Songs / Playlists.
class YtmLoginSheet extends ConsumerStatefulWidget {
  const YtmLoginSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const YtmLoginSheet(),
    );
  }

  @override
  ConsumerState<YtmLoginSheet> createState() => _YtmLoginSheetState();
}

class _YtmLoginSheetState extends ConsumerState<YtmLoginSheet> {
  final TextEditingController _cookieController = TextEditingController();
  bool _showManualCookie = false;

  @override
  void dispose() {
    _cookieController.dispose();
    super.dispose();
  }

  Future<void> _openWebLogin() async {
    final cookie = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const _YtmWebLoginPage(),
      ),
    );
    if (cookie == null || cookie.isEmpty || !mounted) return;
    await _handleCookieCaptured(cookie);
  }

  Future<void> _handleCookieCaptured(String rawCookie) async {
    final saved = await ref.read(ytmAuthProvider.notifier).saveCookie(rawCookie);
    if (!mounted) return;
    if (!saved) {
      showLumenToast(
        context,
        'Could not find SAPISID cookie. Please complete sign-in first.',
      );
      return;
    }

    showLumenToast(context, 'Signed in! Syncing YouTube Music library...');
    final result = await ref.read(ytmSyncControllerProvider).syncLibrary();
    if (!mounted) return;
    showLumenToast(
      context,
      'Synced ${result.likedCount} liked songs & ${result.playlistCount} playlists',
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(ytmAuthProvider);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: GlassContainer(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        blurSigma: 30,
        color: LumenColors.modalSurface.withValues(alpha: 0.94),
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 28),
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
            const SizedBox(height: 18),
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [LumenColors.accent, Color(0xFF9333EA)],
                    ),
                  ),
                  child: const Icon(Icons.person_rounded, color: Colors.white),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        auth.isSignedIn
                            ? (auth.accountName.isNotEmpty
                                ? auth.accountName
                                : 'YouTube Music')
                            : 'YouTube Music Sync',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        auth.isSignedIn
                            ? 'Connected • Syncs Home, Liked Songs & Playlists'
                            : 'Sign in to sync your liked songs, playlists & feed',
                        style: const TextStyle(
                          fontSize: 12,
                          color: LumenColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            if (auth.isSignedIn) ...[
              ElevatedButton.icon(
                onPressed: auth.isSyncing
                    ? null
                    : () async {
                        final res = await ref
                            .read(ytmSyncControllerProvider)
                            .syncLibrary();
                        if (context.mounted) {
                          showLumenToast(
                            context,
                            'Synced ${res.likedCount} liked songs & ${res.playlistCount} playlists',
                          );
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: LumenColors.accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: auth.isSyncing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.sync_rounded),
                label: Text(
                  auth.isSyncing ? 'Syncing Library...' : 'Sync Library Now',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  await WebViewCookieManager().clearCookies();
                  await ref.read(ytmAuthProvider.notifier).signOut();
                  ref.invalidate(homeFeedProvider);
                  if (context.mounted) {
                    showLumenToast(context, 'Signed out of YouTube Music');
                    Navigator.of(context).pop();
                  }
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.logout_rounded, size: 18),
                label: const Text('Sign Out'),
              ),
            ] else ...[
              ElevatedButton.icon(
                onPressed: _openWebLogin,
                style: ElevatedButton.styleFrom(
                  backgroundColor: LumenColors.accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.login_rounded),
                label: const Text(
                  'Sign in with YouTube Music',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () =>
                    setState(() => _showManualCookie = !_showManualCookie),
                child: Text(
                  _showManualCookie
                      ? 'Hide Manual Cookie Input'
                      : 'Or paste YouTube Music cookie manually',
                  style: const TextStyle(
                    fontSize: 12,
                    color: LumenColors.textSecondary,
                  ),
                ),
              ),
              if (_showManualCookie) ...[
                const SizedBox(height: 6),
                TextField(
                  controller: _cookieController,
                  maxLines: 3,
                  style: const TextStyle(fontSize: 12, color: Colors.white),
                  decoration: InputDecoration(
                    hintText: 'Paste Cookie header from music.youtube.com...',
                    hintStyle: const TextStyle(
                      fontSize: 12,
                      color: LumenColors.textMuted,
                    ),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.08),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                ElevatedButton(
                  onPressed: () =>
                      _handleCookieCaptured(_cookieController.text),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'Save & Sync',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _YtmWebLoginPage extends StatefulWidget {
  const _YtmWebLoginPage();

  @override
  State<_YtmWebLoginPage> createState() => _YtmWebLoginPageState();
}

class _YtmWebLoginPageState extends State<_YtmWebLoginPage> {
  late final WebViewController _controller;
  bool _isLoading = true;
  bool _completed = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(
        'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) setState(() => _isLoading = true);
          },
          onPageFinished: (url) async {
            if (mounted) setState(() => _isLoading = false);
            if (url.contains('music.youtube.com')) {
              await _tryExtractCookie();
            }
          },
        ),
      )
      ..loadRequest(
        Uri.parse(
          'https://accounts.google.com/ServiceLogin?service=youtube&continue=https://music.youtube.com/',
        ),
      );
  }

  Future<void> _tryExtractCookie({bool notifyIfMissing = false}) async {
    if (_completed) return;
    try {
      final raw = await _controller.runJavaScriptReturningResult('document.cookie');
      var cookieStr = raw.toString();
      if (cookieStr.startsWith('"') && cookieStr.endsWith('"')) {
        cookieStr = cookieStr.substring(1, cookieStr.length - 1);
      }
      final sapisid = YtmAuthNotifier.extractSapisid(cookieStr);
      if (sapisid.isNotEmpty && mounted) {
        _completed = true;
        Navigator.of(context).pop(cookieStr);
      } else if (notifyIfMissing && mounted) {
        showLumenToast(
          context,
          'Finish signing in on YouTube Music first, then tap Done.',
        );
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: LumenColors.obsidian,
      appBar: AppBar(
        backgroundColor: LumenColors.surface,
        title: const Text(
          'Sign in to YouTube Music',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        actions: [
          TextButton(
            onPressed: () => _tryExtractCookie(notifyIfMissing: true),
            child: const Text(
              'Done',
              style: TextStyle(
                color: LumenColors.accent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_isLoading)
            const LinearProgressIndicator(
              color: LumenColors.accent,
              backgroundColor: Colors.transparent,
            ),
        ],
      ),
    );
  }
}
