import 'package:flutter/material.dart';

import '../domain/money.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'widgets/amount_field.dart';
import 'widgets/dialogs.dart';

/// Set, change or remove the everyday budget.
Future<void> showBudgetSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _BudgetSheet(),
  );
}

class _BudgetSheet extends StatefulWidget {
  const _BudgetSheet();

  @override
  State<_BudgetSheet> createState() => _BudgetSheetState();
}

class _BudgetSheetState extends State<_BudgetSheet> {
  final TextEditingController _amount = TextEditingController();
  bool _warn = true;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final state = AppScope.read(context);
    final b = state.everydayBudget;
    if (b != null) _amount.text = centavosToInput(b);
    _warn = state.budgetWarn;
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save({bool remove = false}) async {
    if (_saving) return;
    final v = parseCentavos(_amount.text);
    if (!remove && (v == null || v <= 0)) {
      setState(() => _error = 'Enter an amount above ₱0');
      return;
    }
    setState(() => _saving = true);
    try {
      await AppScope.read(context)
          .setEverydayBudget(remove ? null : v, warn: _warn);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, 'Could not save: $e');
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final help = state.budgetHelp;
    final hasBudget = state.everydayBudget != null;
    Widget hint(String label, int value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: <Widget>[
              Expanded(child: Text(label)),
              Text(formatPeso(value),
                  style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontFeatures: tabularFigures)),
            ],
          ),
        );
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('Everyday budget', style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              'How much you want to spend each month on daily and one-time '
              'things. Bills, loans and savings are not in it.',
              style: theme.textTheme.bodyMedium?.copyWith(color: muted),
            ),
            const SizedBox(height: 16),
            AmountField(
              controller: _amount,
              label: 'A month',
              autofocus: !hasBudget,
              errorText: _error,
              onChanged: (_) => setState(() => _error = null),
            ),
            if (help.lastMonth > 0 || help.average > 0) ...<Widget>[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('To help you pick',
                        style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                    const SizedBox(height: 4),
                    if (help.lastMonth > 0)
                      hint('Spent last month', help.lastMonth),
                    if (help.average > 0) hint('Average of 3 months', help.average),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _warn,
              onChanged: (v) => setState(() => _warn = v),
              title: const Text('Warn me at 80%'),
              subtitle: const Text(
                  'One reminder when it’s nearly used up. Needs Reminders on '
                  'in Settings.'),
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                if (hasBudget) ...<Widget>[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving ? null : () => _save(remove: true),
                      style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48)),
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('No budget', maxLines: 1, softWrap: false),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48)),
                    child: const Text('Save'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
