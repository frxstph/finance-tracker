import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// A tilted green "PAID" stamp (or "SAVED" for savings) for rows that are
/// done this month (v1.27).
class PaidStamp extends StatelessWidget {
  const PaidStamp({super.key, this.label = 'PAID'});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: label == 'PAID' ? 'Paid' : 'Set aside',
      excludeSemantics: true,
      child: Transform.rotate(
        angle: -8 * math.pi / 180,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(
            color: scheme.primaryContainer.withValues(alpha: 0.6),
            border: Border.all(color: scheme.primary, width: 2.4),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: displayFont,
              fontFamilyFallback: fontFallback,
              fontWeight: FontWeight.w800,
              fontSize: 14,
              letterSpacing: 1.6,
              color: scheme.primary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Swaps a row's Pay button for its stamp with a "stamped" bounce: the
/// stamp drops in from big to its size. Plays only when the state changes
/// on screen (not when a row first appears); instant under reduce motion.
class StampSwitcher extends StatelessWidget {
  const StampSwitcher({super.key, required this.child});

  /// Give each state its own key (e.g. ValueKey('pay'), ValueKey('paid')).
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.of(context).disableAnimations;
    return AnimatedSwitcher(
      duration: reduce ? Duration.zero : const Duration(milliseconds: 420),
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, anim) {
        final isStamp = child.key == const ValueKey<String>('done');
        if (!isStamp) return FadeTransition(opacity: anim, child: child);
        return FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 1.8, end: 1).animate(anim),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}
