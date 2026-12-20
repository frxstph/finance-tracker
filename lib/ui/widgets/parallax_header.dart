import 'package:flutter/material.dart';

/// The top of a list page (month, filters, totals) that moves at half the
/// scroll speed and fades out as the list scrolls, so the cards seem to
/// slide past it. It is clipped to its own space, so it slips away behind
/// an edge instead of showing through between cards.
///
/// Put it as the first child of a ListView: it follows that list's scroll.
/// Phones set to reduce motion get a plain header.
class ParallaxHeader extends StatelessWidget {
  const ParallaxHeader({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final position = Scrollable.maybeOf(context)?.position;
    if (position == null || MediaQuery.of(context).disableAnimations) {
      return child;
    }
    return ClipRect(
      child: AnimatedBuilder(
        animation: position,
        child: child,
        builder: (context, child) {
          final y = position.hasPixels && position.pixels > 0
              ? position.pixels
              : 0.0;
          return Transform.translate(
            offset: Offset(0, y * 0.5),
            child: Opacity(
              opacity: (1 - y / 180).clamp(0.0, 1.0),
              child: child,
            ),
          );
        },
      ),
    );
  }
}
