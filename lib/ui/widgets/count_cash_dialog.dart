import 'package:flutter/material.dart';

import '../../data/app_prefs.dart';
import '../../domain/accounts.dart';
import '../../domain/money.dart';
import '../../state/app_state.dart';
import 'amount_field.dart';
import 'dialogs.dart';

/// "Count my cash": type what is actually in your wallet; the difference
/// from the app's Cash balance becomes an adjustment dated today.
Future<void> showCountCashDialog(BuildContext context) =>
    showCountDialog(context, accountId: null);

/// Count one account (null = Cash): type what you really have (for a bank
/// or e-wallet, the balance its app shows); the difference becomes an
/// adjustment on that account only. A dollar account is counted in dollars.
/// Returns false when cancelled.
Future<bool> showCountDialog(BuildContext context, {required int? accountId}) async {
  final state = AppScope.read(context);
  final rate = PrefsScope.read(context).usdRate;
  final usd = state.accountById(accountId)?.usd ?? false;
  final actual = await showDialog<int>(
    context: context,
    builder: (_) => _CountDialog(
      name: state.accountName(accountId),
      appBalance: state.balanceOf(accountId),
      usd: usd,
      rate: rate,
    ),
  );
  if (actual == null || !context.mounted) return false;
  final name = state.accountName(accountId);
  try {
    final diff = await state.countAccount(accountId, actual);
    if (!context.mounted) return true;
    showMessage(
      context,
      diff == 0
          ? '$name already matches. Nothing changed.'
          : diff > 0
              ? 'Added ${formatPeso(diff)} to $name'
              : 'Took ${formatPeso(-diff)} from $name',
    );
  } catch (e) {
    if (!context.mounted) return true;
    showMessage(context, 'Could not save: $e');
  }
  return true;
}

class _CountDialog extends StatefulWidget {
  const _CountDialog({
    required this.name,
    required this.appBalance,
    required this.usd,
    required this.rate,
  });

  final String name;

  /// The app's balance, in peso centavos.
  final int appBalance;
  final bool usd;

  /// Centavos per $1.
  final int rate;

  @override
  State<_CountDialog> createState() => _CountDialogState();
}

class _CountDialogState extends State<_CountDialog> {
  final TextEditingController _amount = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  /// What was typed, in peso centavos.
  int? get _value {
    final typed = parseCentavos(_amount.text);
    if (typed == null) return null;
    return widget.usd ? toPesoCentavos(typed, widget.rate) : typed;
  }

  void _submit() {
    final value = _value;
    if (value == null) {
      setState(() => _error = 'Enter an amount');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final value = _value;
    final diff = value == null ? null : value - widget.appBalance;
    String? diffText;
    if (diff != null) {
      diffText = diff == 0
          ? 'Matches the app'
          : diff > 0
              ? 'Adds ${formatPeso(diff)} as an adjustment'
              : 'Takes ${formatPeso(-diff)} off as an adjustment';
    }
    final has = widget.usd
        ? '${formatUsd(toUsdCents(widget.appBalance, widget.rate))} '
            '(${formatPeso(widget.appBalance)})'
        : formatPeso(widget.appBalance);
    final isCash = widget.name == 'Cash';
    return AlertDialog(
      title: Text(isCash ? 'Count your cash' : 'Count ${widget.name}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('The app has $has in ${widget.name} up to today.'),
            const SizedBox(height: 16),
            AmountField(
              controller: _amount,
              label: isCash
                  ? 'Cash you actually have'
                  : 'Balance in your ${widget.name} app',
              prefix: widget.usd ? '\$ ' : '₱ ',
              autofocus: true,
              errorText: _error,
              textInputAction: TextInputAction.done,
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) => _submit(),
            ),
            if (diffText != null) ...<Widget>[
              const SizedBox(height: 12),
              Text(diffText, style: theme.textTheme.bodyMedium),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}
