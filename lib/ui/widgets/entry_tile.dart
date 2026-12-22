import 'package:flutter/material.dart';

import '../../domain/models.dart';
import '../../domain/money.dart';
import '../../state/app_state.dart';
import '../theme.dart';
import '../privacy.dart';

/// One entry row: type icon, title, amount, camera icon when it has a photo.
class EntryTile extends StatelessWidget {
  const EntryTile({
    super.key,
    required this.entry,
    required this.onTap,
    this.onLongPress,
  });

  final Entry entry;
  final VoidCallback onTap;

  /// Long-press actions (Edit, Copy as new, Delete) where offered.
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final isIncome = entry.type.isMoneyIn;
    final amountText = isIncome && !entry.type.isTransfer
        ? '+${peso(entry.amount)}'
        : peso(entry.amount);
    // "Daily · GCash" when the money wasn't Cash; transfers name both
    // accounts in the title already.
    final where = entry.accountId == null || entry.type.isTransfer
        ? ''
        : ' · ${state.accountName(entry.accountId)}';
    return ListTile(
      onTap: onTap,
      onLongPress: onLongPress,
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.secondaryContainer,
        foregroundColor: theme.colorScheme.onSecondaryContainer,
        child: Icon(iconForType(entry.type), size: 20),
      ),
      title: Text(
        state.titleFor(entry),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text('${entry.type.label}$where'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (entry.hasPhoto) ...<Widget>[
            Icon(Icons.photo_camera_outlined,
                size: 16, color: theme.colorScheme.outline),
            const SizedBox(width: 8),
          ],
          Text(
            amountText,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: isIncome ? incomeColor(context) : null,
              fontWeight: isIncome ? FontWeight.w600 : null,
              fontFeatures: tabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}
