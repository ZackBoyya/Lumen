import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../widgets/glass_widgets.dart';
import 'app_update_service.dart';

/// Neon obsidian modal dialog notifying users whenever a newer release is
/// available on GitHub Releases.
class AppUpdateDialog extends StatelessWidget {
  const AppUpdateDialog({
    super.key,
    required this.info,
    required this.onOpenUrl,
  });

  final AppUpdateInfo info;
  final Future<bool> Function(String url) onOpenUrl;

  static Future<void> show(
    BuildContext context,
    AppUpdateInfo info, {
    required Future<bool> Function(String url) onOpenUrl,
  }) {
    return showDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (_) => AppUpdateDialog(info: info, onOpenUrl: onOpenUrl),
    );
  }

  @override
  Widget build(BuildContext context) {
    final heading = info.isPrerelease ? 'UAT Update Available' : 'Update Available';
    final hasDirectApk = info.downloadUrl != info.releasePageUrl;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: GlassContainer(
        borderRadius: BorderRadius.circular(26),
        blurSigma: 30,
        color: LumenColors.modalSurface.withValues(alpha: 0.96),
        border: Border.all(
          color: LumenColors.accent.withValues(alpha: 0.35),
          width: 1,
        ),
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LumenColors.lumenGradient,
                    boxShadow: [
                      BoxShadow(
                        color: LumenColors.accent.withValues(alpha: 0.35),
                        blurRadius: 16,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.system_update_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        heading,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        info.releaseTitle,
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
              ],
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.09),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      info.currentVersionLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: LumenColors.textSecondary,
                      ),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      size: 15,
                      color: LumenColors.cyan,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: LumenColors.accent.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: LumenColors.accent.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      info.latestTag,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (info.releaseNotes.isNotEmpty) ...[
              const SizedBox(height: 14),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 150),
                child: SingleChildScrollView(
                  child: Text(
                    info.releaseNotes,
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.45,
                      color: LumenColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            ElevatedButton.icon(
              onPressed: () async {
                final opened = await onOpenUrl(info.downloadUrl);
                if (!context.mounted) return;
                Navigator.of(context, rootNavigator: true).pop();
                if (!opened) {
                  showLumenToast(
                    context,
                    'Could not open browser for update download',
                  );
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: LumenColors.accent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.download_rounded, size: 19),
              label: const Text(
                'Download Update',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (hasDirectApk)
                  Expanded(
                    child: TextButton(
                      onPressed: () async {
                        await onOpenUrl(info.releasePageUrl);
                        if (context.mounted) {
                          Navigator.of(context, rootNavigator: true).pop();
                        }
                      },
                      child: const Text(
                        'Release Notes',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: LumenColors.cyan,
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: TextButton(
                    onPressed: () =>
                        Navigator.of(context, rootNavigator: true).pop(),
                    child: const Text(
                      'Later',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: LumenColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
