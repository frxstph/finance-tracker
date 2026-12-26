import 'package:flutter/material.dart';

import '../../domain/models.dart';
import '../theme.dart';

/// One tile per type you can pick by hand. "Loan received" only
/// shows when editing an entry of that type. Both adjustment directions
/// share one "Adjustment" tile; picking it starts as "add to cash".
class TypeSelector extends StatelessWidget {
  const TypeSelector({super.key, required this.value, required this.onChanged});

  final EntryType value;
  final ValueChanged<EntryType> onChanged;

  @override
  Widget build(BuildContext context) {
    final types = <EntryType>[
      for (final t in EntryType.values)
        if (t.userSelectable || (t == value && !t.isAdjustment)) t,
    ];
    // v1.27: tiles, three to a row, with a check on the chosen one.
    return LayoutBuilder(
      builder: (context, box) {
        const gap = 8.0;
        final w = (box.maxWidth - gap * 2) / 3;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: <Widget>[
            for (final t in types)
              SizedBox(
                width: w,
                child: _TypeTile(
                  type: t,
                  selected: t == value ||
                      (t == EntryType.adjustIn && value.isAdjustment),
                  onTap: () {
                    if (t.isAdjustment && value.isAdjustment) return;
                    onChanged(t);
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}

class _TypeTile extends StatelessWidget {
  const _TypeTile({
    required this.type,
    required this.selected,
    required this.onTap,
  });

  final EntryType type;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? scheme.primaryContainer : scheme.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected ? scheme.primary : scheme.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 64,
            child: Stack(
              children: <Widget>[
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(iconForType(type), size: 22, color: scheme.onSurface),
                      const SizedBox(height: 4),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            type.isAdjustment ? 'Adjustment' : type.label,
                            maxLines: 1,
                            softWrap: false,
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (selected)
                  Positioned(
                    top: 5,
                    right: 5,
                    child: Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.check, size: 13, color: scheme.onPrimary),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
