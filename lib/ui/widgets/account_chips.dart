import 'package:flutter/material.dart';

import '../../state/app_state.dart';

/// Pick Cash or one of your accounts; null means Cash.
class AccountChips extends StatelessWidget {
  const AccountChips({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final int? selected;
  final ValueChanged<int?> onSelected;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    Widget chip(int? id, String name) => ChoiceChip(
          label: Text(name),
          selected: selected == id,
          onSelected: (_) => onSelected(id),
        );
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: <Widget>[
        chip(null, 'Cash'),
        for (final a in state.accounts)
          if (a.id != null) chip(a.id, a.name),
      ],
    );
  }
}
