import 'package:flutter/material.dart';

/// Page colour behind grouped cards (Entries, Monthly). A soft tint, so
/// the white cards stand out without heavy shadows.
Color groupedPageColor(BuildContext context) =>
    Theme.of(context).colorScheme.surface;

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
        // v1.27: a thin border instead of a shadow, like the cards.
        decoration: BoxDecoration(
          borderRadius: _radius,
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Material(
          color: scheme.surfaceContainerLowest,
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
