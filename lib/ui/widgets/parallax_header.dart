import 'package:flutter/material.dart';

/// The top of a list page (month, filters, totals) that drifts up a little
/// slower than the list and fades out smoothly, so the cards below slide
/// up over it.
///
/// Put it as the first child of a ListView: it follows that list's scroll.
/// It is drawn once (RepaintBoundary) and then only moved and faded, which
/// keeps scrolling smooth. Phones set to reduce motion get a plain header.
class ParallaxHeader extends StatelessWidget {
  const ParallaxHeader({super.key, required this.child});

  final Widget child;

  /// How much slower than the list the header moves (0.25 = it moves at
  /// 75% of the scroll speed).
  static const double lag = 0.25;

  /// Scroll distance over which the header fades out.
  static const double fadeDistance = 140;

  @override
  Widget build(BuildContext context) {
    final position = Scrollable.maybeOf(context)?.position;
    if (position == null || MediaQuery.of(context).disableAnimations) {
      return child;
    }
    return AnimatedBuilder(
      animation: position,
      child: RepaintBoundary(child: child),
      builder: (context, child) {
        final y = position.hasPixels && position.pixels > 0
            ? position.pixels
            : 0.0;
        final t = (y / fadeDistance).clamp(0.0, 1.0);
        final opacity = 1 - Curves.easeOut.transform(t);
        Widget out = child!;
        if (opacity < 1) out = Opacity(opacity: opacity, child: out);
        if (y > 0) {
          out = Transform.translate(offset: Offset(0, y * lag), child: out);
        }
        return out;
      },
    );
  }
}
