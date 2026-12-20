import 'package:flutter/material.dart';

/// Try new look ("Grouped cards"): page colour behind the cards. A soft
/// tint, so the white cards stand out without heavy shadows.
Color groupedPageColor(BuildContext context) =>
    Theme.of(context).colorScheme.surfaceContainerLow;

/// Rows (ListTiles) in one rounded card with thin lines between them.
/// Light mode: a white card on a very light, wide shadow. Dark mode: a
/// slightly lighter card and no shadow, since shadows don't show on dark.
class GroupCard extends StatelessWidget {
  const GroupCard({
    super.key,
    required this.children,
    this.margin = const EdgeInsets.fromLTRB(16, 4, 16, 4),
  });

  final List<Widget> children;
  final EdgeInsetsGeometry margin;

  static const BorderRadius _radius = BorderRadius.all(Radius.circular(20));

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(Divider(
          height: 1,
          thickness: 1,
          indent: 16,
          endIndent: 16,
          color: scheme.outlineVariant.withValues(alpha: 0.5),
        ));
      }
      rows.add(children[i]);
    }
    return Padding(
      padding: margin,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: _radius,
          boxShadow: dark
              ? null
              : <BoxShadow>[
                  BoxShadow(
                    color: const Color(0xFF0F3D26).withValues(alpha: 0.04),
                    blurRadius: 2,
                    offset: const Offset(0, 1),
                  ),
                  BoxShadow(
                    color: const Color(0xFF0F3D26).withValues(alpha: 0.06),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
        ),
        child: Material(
          color: dark
              ? scheme.surfaceContainerHigh
              : scheme.surfaceContainerLowest,
          borderRadius: _radius,
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: rows,
            ),
          ),
        ),
      ),
    );
  }
}
