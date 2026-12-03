import 'dart:math' as math;
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/artwork_palette.dart';

/// Animated 3-blob blurred mesh gradient driven by the active track's artwork palette.
class MeshGradientBackground extends StatefulWidget {
  const MeshGradientBackground({super.key, required this.palette});

  final ArtworkPalette palette;

  @override
  State<MeshGradientBackground> createState() => _MeshGradientBackgroundState();
}

class _MeshGradientBackgroundState extends State<MeshGradientBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 16),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Container(color: const Color(0xFF0A0A0C)),
        AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = _controller.value * 2 * math.pi;
            return LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth;
                final h = constraints.maxHeight;
                return Stack(
                  children: [
                    _AnimatedBlob(
                      color: widget.palette.primary,
                      size: w * 0.85,
                      left: -w * 0.18 + math.sin(t) * 32,
                      top: -h * 0.08 + math.cos(t) * 24,
                    ),
                    _AnimatedBlob(
                      color: widget.palette.secondary,
                      size: w * 0.95,
                      left: w * 0.25 + math.cos(t * 0.8) * 36,
                      top: h * 0.30 + math.sin(t * 0.8) * 28,
                    ),
                    _AnimatedBlob(
                      color: widget.palette.tertiary,
                      size: w * 0.85,
                      left: w * 0.05 + math.sin(t * 1.2) * 26,
                      top: h * 0.62 + math.cos(t * 1.2) * 34,
                    ),
                  ],
                );
              },
            );
          },
        ),
        BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 75, sigmaY: 75),
          child: Container(
            color: Colors.black.withValues(alpha: 0.42),
          ),
        ),
      ],
    );
  }
}

class _AnimatedBlob extends StatelessWidget {
  const _AnimatedBlob({
    required this.color,
    required this.size,
    required this.left,
    required this.top,
  });

  final Color color;
  final double size;
  final double left;
  final double top;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: left,
      top: top,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeInOut,
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color.withValues(alpha: 0.82),
        ),
      ),
    );
  }
}
