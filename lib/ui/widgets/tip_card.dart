import 'package:flutter/material.dart';

import '../../data/app_prefs.dart';
import 'coin_pal.dart';

/// A one-time tip from Coin pal. Gone for good after Got it.
class TipCard extends StatelessWidget {
  const TipCard({super.key, required this.id, required this.text});

  /// Remembered once closed, so it never comes back.
  final String id;
  final String text;

  @override
  Widget build(BuildContext context) {
    final prefs = PrefsScope.of(context);
    if (prefs.tipSeen(id)) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        child: Row(
          children: <Widget>[
            const CoinPal(size: 44, mood: CoinPalMood.wink),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Tip',
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  Text(
                    text,
                    style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () => prefs.markTipSeen(id),
              child: const Text('Got it'),
            ),
          ],
        ),
      ),
    );
  }
}
