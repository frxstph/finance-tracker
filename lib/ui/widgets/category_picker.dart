import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/categories.dart';

/// "Expense category" chips. [pickedFrom] shows a small "Picked from
/// Jollibee" tag while the category was chosen for you.
class CategoryPicker extends StatelessWidget {
  const CategoryPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.pickedFrom,
  });

  final ExpenseCategory? value;
  final ValueChanged<ExpenseCategory?> onChanged;
  final String? pickedFrom;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text('Expense category',
                  style: theme.textTheme.labelLarge
                      ?.copyWith(color: scheme.onSurfaceVariant)),
              if (pickedFrom != null && value != null)
                Container(
                  height: 24,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(Icons.auto_awesome, size: 12, color: scheme.primary),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          'Picked from $pickedFrom',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: scheme.primary),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: <Widget>[
            for (final c in ExpenseCategory.values)
              ChoiceChip(
                label: Text(c.label),
                selected: value == c,
                onSelected: (on) {
                  HapticFeedback.selectionClick();
                  onChanged(on ? c : null);
                },
              ),
          ],
        ),
      ],
    );
  }
}
