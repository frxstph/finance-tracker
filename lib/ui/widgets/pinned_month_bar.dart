import 'package:flutter/material.dart';

import 'month_switcher.dart';

/// A tab page with the month bar pinned on top: the list scrolls under it,
/// and a thin shadow appears on the bar once anything has slid under.
class PinnedMonthBar extends StatefulWidget {
  const PinnedMonthBar({
    super.key,
    required this.child,
    this.color,
    this.showBar = true,
  });

  /// The page's scrolling list.
  final Widget child;

  /// The bar's background (the page colour). Defaults to the surface.
  final Color? color;

  /// False hides the bar (Entries on "All months" or while searching).
  final bool showBar;

  @override
  State<PinnedMonthBar> createState() => _PinnedMonthBarState();
}

class _PinnedMonthBarState extends State<PinnedMonthBar> {
  bool _under = false;

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    final under = n.metrics.pixels > 0.5;
    if (under != _under) setState(() => _under = under);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.showBar) return widget.child;
    final scheme = Theme.of(context).colorScheme;
    final color = widget.color ?? scheme.surface;
    return Stack(
      children: <Widget>[
        Positioned.fill(
          top: MonthSwitcher.height,
          child: NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: widget.child,
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            decoration: BoxDecoration(
              color: color,
              boxShadow: _under
                  ? <BoxShadow>[
                      BoxShadow(
                        color: scheme.shadow.withValues(alpha: 0.12),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : const <BoxShadow>[],
            ),
            child: const MonthSwitcher(),
          ),
        ),
      ],
    );
  }
}
