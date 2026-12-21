import 'package:flutter/material.dart';

/// A short "it went through" pulse in the middle of the screen: a green
/// check pops in and a soft ring grows out and fades. Goes with the light
/// vibration on Pay, Received, Set aside and Save. Skipped when the phone
/// asks for reduced motion. Taps go straight through it.
///
/// Call it before closing a page: it sits on the app's top overlay, so it
/// keeps playing on the page underneath.
void showSavePulse(BuildContext context) {
  if (MediaQuery.of(context).disableAnimations) return;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  final color = Theme.of(context).colorScheme.primary;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _SavePulse(color: color, onDone: () => entry.remove()),
  );
  overlay.insert(entry);
}

class _SavePulse extends StatefulWidget {
  const _SavePulse({required this.color, required this.onDone});

  final Color color;
  final VoidCallback onDone;

  @override
  State<_SavePulse> createState() => _SavePulseState();
}

class _SavePulseState extends State<_SavePulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );

  // The check pops in (small → a bit big → settles) in the first half.
  late final Animation<double> _pop = TweenSequence<double>(<TweenSequenceItem<double>>[
    TweenSequenceItem<double>(
      tween: Tween<double>(begin: 0.5, end: 1.12)
          .chain(CurveTween(curve: Curves.easeOut)),
      weight: 30,
    ),
    TweenSequenceItem<double>(
      tween: Tween<double>(begin: 1.12, end: 1)
          .chain(CurveTween(curve: Curves.easeInOut)),
      weight: 20,
    ),
    TweenSequenceItem<double>(tween: ConstantTween<double>(1), weight: 50),
  ]).animate(_c);

  // Everything fades out at the end.
  late final Animation<double> _fade = Tween<double>(begin: 1, end: 0)
      .animate(CurvedAnimation(parent: _c, curve: const Interval(0.7, 1)));

  // The ring grows out and fades.
  late final Animation<double> _ring = CurvedAnimation(
      parent: _c, curve: const Interval(0, 0.75, curve: Curves.easeOut));

  @override
  void initState() {
    super.initState();
    _c.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Center(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final r = _ring.value;
            return Opacity(
              opacity: _fade.value,
              child: SizedBox(
                width: 160,
                height: 160,
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    Transform.scale(
                      scale: 0.6 + 1.2 * r,
                      child: Container(
                        width: 76,
                        height: 76,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: widget.color.withValues(alpha: 0.35 * (1 - r)),
                        ),
                      ),
                    ),
                    Transform.scale(
                      scale: _pop.value,
                      child: Container(
                        width: 76,
                        height: 76,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: widget.color,
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: widget.color.withValues(alpha: 0.35),
                              blurRadius: 18,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: const Icon(Icons.check_rounded,
                            color: Colors.white, size: 44),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
