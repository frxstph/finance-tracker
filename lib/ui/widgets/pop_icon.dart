import 'package:flutter/material.dart';

/// A selected tab icon that pops in: a little small, a bit big, then
/// settles (v1.27). Material's tab bar swaps in the selected icon when a
/// tab is chosen, so this plays once per tap. Still under reduce motion.
class PopIcon extends StatelessWidget {
  const PopIcon(this.icon, {super.key});

  final IconData icon;

  static double _scale(double t) {
    if (t < 0.55) {
      return 0.82 + (1.14 - 0.82) * Curves.easeOut.transform(t / 0.55);
    }
    return 1.14 + (1 - 1.14) * Curves.easeInOut.transform((t - 0.55) / 0.45);
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) return Icon(icon);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 380),
      builder: (context, t, child) =>
          Transform.scale(scale: _scale(t), child: child),
      child: Icon(icon),
    );
  }
}
