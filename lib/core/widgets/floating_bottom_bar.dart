import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'glass_widgets.dart';

class BottomNavTab {
  const BottomNavTab({
    required this.label,
    required this.icon,
  });

  final String label;
  final IconData icon;
}

/// BitChord-inspired floating frosted glass pill navigation bar with
/// spring-animated sliding capsule indicator, horizontal drag scrubbing,
/// and Lumen's neon obsidian accent styling.
class FloatingBottomBar extends StatefulWidget {
  const FloatingBottomBar({
    super.key,
    required this.tabs,
    required this.selectedIndex,
    required this.onTabSelected,
  });

  final List<BottomNavTab> tabs;
  final int selectedIndex;
  final ValueChanged<int> onTabSelected;

  @override
  State<FloatingBottomBar> createState() => _FloatingBottomBarState();
}

class _FloatingBottomBarState extends State<FloatingBottomBar> {
  static const double _pillInset = 4;
  static const double _tabGap = 6;
  double _dragOffset = 0;

  @override
  void didUpdateWidget(covariant FloatingBottomBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      _dragOffset = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.tabs.length;
    return GlassContainer(
      borderRadius: BorderRadius.circular(999),
      blurSigma: 30,
      color: LumenColors.glassBarFill,
      border: Border.all(
        color: Colors.white.withValues(alpha: 0.12),
        width: 1,
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.52),
          blurRadius: 28,
          offset: const Offset(0, 10),
        ),
        BoxShadow(
          color: LumenColors.violet.withValues(alpha: 0.12),
          blurRadius: 24,
          offset: const Offset(0, 4),
        ),
      ],
      padding: const EdgeInsets.all(_pillInset),
      child: SizedBox(
        height: 54,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final rowWidth = constraints.maxWidth;
            final tabWidth = n > 0 ? (rowWidth - _tabGap * (n - 1)) / n : 0.0;
            final tabStep = n > 0 ? (rowWidth + _tabGap) / n : 0.0;
            final maxOffset = math.max(0.0, (n - 1) * tabStep);
            final targetOffset =
                (widget.selectedIndex * tabStep + _dragOffset).clamp(
              0.0,
              maxOffset,
            );

            return GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: (_) => setState(() => _dragOffset = 0),
              onHorizontalDragUpdate: (details) {
                if (tabStep <= 0) return;
                setState(() {
                  final next = (widget.selectedIndex * tabStep +
                          _dragOffset +
                          details.delta.dx)
                      .clamp(0.0, maxOffset);
                  _dragOffset = next - widget.selectedIndex * tabStep;
                });
              },
              onHorizontalDragCancel: () => setState(() => _dragOffset = 0),
              onHorizontalDragEnd: (_) {
                if (tabStep > 0) {
                  final resolved =
                      ((widget.selectedIndex * tabStep + _dragOffset) / tabStep)
                          .round()
                          .clamp(0, n - 1);
                  if (resolved != widget.selectedIndex) {
                    widget.onTabSelected(resolved);
                  }
                }
                setState(() => _dragOffset = 0);
              },
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  if (tabWidth > 0)
                    AnimatedPositioned(
                      duration: _dragOffset != 0
                          ? Duration.zero
                          : const Duration(milliseconds: 300),
                      curve: Curves.easeOutBack,
                      left: targetOffset,
                      top: 0,
                      bottom: 0,
                      width: tabWidth,
                      child: Container(
                        decoration: BoxDecoration(
                          color: LumenColors.accent.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: LumenColors.accent.withValues(alpha: 0.34),
                            width: 1,
                          ),
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      for (var i = 0; i < n; i++) ...[
                        if (i > 0) const SizedBox(width: _tabGap),
                        Expanded(
                          child: _BottomBarTabItem(
                            tab: widget.tabs[i],
                            selected: i == widget.selectedIndex,
                            onTap: () => widget.onTabSelected(i),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _BottomBarTabItem extends StatelessWidget {
  const _BottomBarTabItem({
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  final BottomNavTab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? LumenColors.accent : LumenColors.textSecondary;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedScale(
            scale: selected ? 1.08 : 1.0,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutBack,
            child: Icon(tab.icon, color: color, size: 25),
          ),
          const SizedBox(height: 1),
          Text(
            tab.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              letterSpacing: 0.4,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
