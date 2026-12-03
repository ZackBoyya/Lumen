import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/glass_widgets.dart';
import '../../player/player_providers.dart';

/// Displays live audio stream telemetry (codec, bitrate, sample rate, buffer health).
class StatsForNerdsModal extends ConsumerWidget {
  const StatsForNerdsModal({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.7),
      builder: (_) => const StatsForNerdsModal(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final telemetry = ref.watch(telemetryProvider).valueOrNull;

    final codec = telemetry?.codec ?? 'Opus';
    final bitrate = '${telemetry?.bitrateKbps ?? 160} kbps';
    final sampleKhz = ((telemetry?.sampleRateHz ?? 48000) / 1000)
        .toStringAsFixed((telemetry?.sampleRateHz ?? 48000) % 1000 == 0 ? 0 : 1);
    final sampleDepth = '$sampleKhz kHz / ${telemetry?.bitDepth ?? 16}-bit';
    final source = telemetry?.streamSource ?? 'YouTube Music';
    final buffer =
        '${(telemetry?.bufferHealthSeconds ?? 0).toStringAsFixed(1)}s cached (just_audio)';
    final engine =
        '${(telemetry?.speed ?? 1.0).toStringAsFixed(2)}x • ${telemetry?.crossfadeSeconds ?? 0}s fade • ${(telemetry?.gaplessEnabled ?? true) ? 'Gapless' : 'Standard'}';

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20),
      child: GlassContainer(
        borderRadius: BorderRadius.circular(24),
        blurSigma: 24,
        color: LumenColors.modalSurface,
        border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(Icons.circle, size: 10, color: LumenColors.emerald),
                    SizedBox(width: 8),
                    Text(
                      'Stats for Nerds',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
                GestureDetector(
                  onTap: () => Navigator.of(context).pop(),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.10),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: const Icon(Icons.close_rounded,
                        size: 16, color: Colors.white),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _StatRow(label: 'Audio Codec', value: codec),
            _StatRow(
              label: 'Bitrate',
              value: bitrate,
              valueColor: LumenColors.emerald,
            ),
            _StatRow(label: 'Sample Rate / Depth', value: sampleDepth),
            _StatRow(
              label: 'Stream Source',
              value: source,
              valueColor: LumenColors.amber,
            ),
            _StatRow(
              label: 'Buffer Health',
              value: buffer,
              valueColor: LumenColors.cyan,
            ),
            _StatRow(label: 'Engine Config', value: engine, showDivider: false),
          ],
        ),
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({
    required this.label,
    required this.value,
    this.valueColor = Colors.white,
    this.showDivider = true,
  });

  final String label;
  final String value;
  final Color valueColor;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        border: showDivider
            ? Border(
                bottom: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
              )
            : null,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: LumenColors.textSecondary,
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontFamily: 'monospace',
                fontWeight: FontWeight.w600,
                color: valueColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
