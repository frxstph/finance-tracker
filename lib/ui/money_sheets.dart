import 'package:flutter/material.dart';

import '../data/app_prefs.dart';
import '../domain/accounts.dart';
import '../domain/models.dart';
import '../domain/money.dart';
import '../state/app_state.dart';
import 'widgets/amount_field.dart';
import 'widgets/dialogs.dart';
import 'widgets/picker_field.dart';

/// Picker value for Cash (accounts use their ids).
const int _cash = -1;

int? _accountFromPick(int pick) => pick == _cash ? null : pick;
int _pickFromAccount(int? id) => id ?? _cash;

/// Cash first, then every saved account.
Map<int, String> _accountChoices(AppState state) => <int, String>{
      _cash: 'Cash',
      for (final a in state.accounts)
        if (a.id != null) a.id!: a.usd ? '${a.name} (\$)' : a.name,
    };

/// Opens "Move money": between two accounts, or out of a savings fund.
Future<void> showMoveMoneySheet(
  BuildContext context, {
  int? from,
  Bill? fund,
  bool fromSavings = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _MoveMoneySheet(
      initialFrom: from,
      initialFund: fund,
      fromSavings: fromSavings || fund != null,
    ),
  );
}

class _MoveMoneySheet extends StatefulWidget {
  const _MoveMoneySheet({
    this.initialFrom,
    this.initialFund,
    required this.fromSavings,
  });

  final int? initialFrom;
  final Bill? initialFund;
  final bool fromSavings;

  @override
  State<_MoveMoneySheet> createState() => _MoveMoneySheetState();
}

class _MoveMoneySheetState extends State<_MoveMoneySheet> {
  final TextEditingController _amount = TextEditingController();
  late bool _savings = widget.fromSavings;
  late int _from = _pickFromAccount(widget.initialFrom);
  late int _to = _from == _cash ? _firstOther(_cash) : _cash;
  int? _fundId;
  int _into = _cash;
  bool _putBack = true;
  String? _error;
  bool _saving = false;

  int _firstOther(int not) {
    final state = AppScope.read(context);
    for (final k in _accountChoices(state).keys) {
      if (k != not) return k;
    }
    return not;
  }

  @override
  void initState() {
    super.initState();
    _fundId = widget.initialFund?.id;
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  bool _isUsd(AppState state, int pick) =>
      state.accountById(_accountFromPick(pick))?.usd ?? false;

  Future<void> _submit() async {
    if (_saving) return;
    final state = AppScope.read(context);
    final rate = PrefsScope.read(context).usdRate;
    final typed = parseCentavos(_amount.text);
    if (typed == null || typed <= 0) {
      setState(() => _error = 'Enter an amount');
      return;
    }
    setState(() => _saving = true);
    try {
      if (_savings) {
        final fund = state.billById(_fundId);
        if (fund == null) {
          setState(() {
            _saving = false;
            _error = 'Choose which savings';
          });
          return;
        }
        await state.takeFromSavings(
          fund,
          amount: typed,
          into: _accountFromPick(_into),
          putBack: _putBack,
        );
      } else {
        final usd = _isUsd(state, _from);
        await state.transferMoney(
          from: _accountFromPick(_from),
          to: _accountFromPick(_to),
          amount: usd ? toPesoCentavos(typed, rate) : typed,
          usdAmount: usd ? typed : null,
        );
      }
    } on ActionNotAllowed catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.message;
      });
      return;
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, 'Could not save: $e');
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Widget _dropdown({
    required String label,
    required int value,
    required Map<int, String> choices,
    required ValueChanged<int> onChanged,
  }) {
    return PickerField(
      label: label,
      hint: 'Choose',
      value: value,
      choices: choices,
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final rate = PrefsScope.of(context).usdRate;
    final theme = Theme.of(context);
    final accounts = _accountChoices(state);
    final funds = <int, String>{
      for (final b in state.bills)
        if (b.savings && b.id != null && state.fundOf(b).balance > 0)
          b.id!: '${b.name} · ${formatPeso(state.fundOf(b).balance)}',
    };
    final usd = !_savings && _isUsd(state, _from);
    final typed = parseCentavos(_amount.text);
    final amount = typed ?? 0;

    final children = <Widget>[
      SegmentedButton<bool>(
        segments: const <ButtonSegment<bool>>[
          ButtonSegment<bool>(value: false, label: FittedBox(fit: BoxFit.scaleDown, child: Text('Between accounts', maxLines: 1, softWrap: false))),
          ButtonSegment<bool>(value: true, label: FittedBox(fit: BoxFit.scaleDown, child: Text('From savings', maxLines: 1, softWrap: false))),
        ],
        selected: <bool>{_savings},
        showSelectedIcon: false,
        onSelectionChanged: (v) => setState(() {
          _savings = v.first;
          _error = null;
        }),
      ),
      const SizedBox(height: 16),
      Text(_savings ? 'Take from savings' : 'Move money',
          style: theme.textTheme.titleLarge),
      const SizedBox(height: 16),
    ];

    if (_savings) {
      if (funds.isEmpty) {
        children.add(const Text(
            'Nothing in savings yet. Set money aside on the Monthly tab '
            'first.'));
      } else {
        children.addAll(<Widget>[
          _dropdown(
            label: 'From',
            value: _fundId ?? -2,
            choices: funds,
            onChanged: (v) => setState(() {
              _fundId = v;
              _error = null;
            }),
          ),
          const SizedBox(height: 12),
          _dropdown(
            label: 'Into',
            value: _into,
            choices: accounts,
            onChanged: (v) => setState(() => _into = v),
          ),
          const SizedBox(height: 12),
          AmountField(
            controller: _amount,
            autofocus: true,
            errorText: _error,
            onChanged: (_) => setState(() => _error = null),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _putBack,
            onChanged: (v) => setState(() => _putBack = v),
            title: const Text("I'll put it back"),
            subtitle: const Text(
                "We'll remind you once. You can change this later."),
          ),
          Text(
            'Not income and not spending. Your cash goes up, your savings '
            'go down.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saving ? null : _submit,
            style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48)),
            child: Text(amount > 0 ? 'Take ${formatPeso(amount)}' : 'Take'),
          ),
        ]);
      }
    } else if (accounts.length < 2) {
      children.add(const Text(
          'Add an account first (GCash, a bank) to move money between it '
          'and Cash.'));
    } else {
      children.addAll(<Widget>[
        _dropdown(
          label: 'From',
          value: _from,
          choices: accounts,
          onChanged: (v) => setState(() {
            _from = v;
            if (_to == v) _to = _firstOther(v);
            _error = null;
          }),
        ),
        const SizedBox(height: 12),
        _dropdown(
          label: 'Into',
          value: _to,
          choices: <int, String>{
            for (final e in accounts.entries)
              if (e.key != _from) e.key: e.value,
          },
          onChanged: (v) => setState(() => _to = v),
        ),
        const SizedBox(height: 12),
        AmountField(
          controller: _amount,
          autofocus: true,
          prefix: usd ? '\$ ' : '₱ ',
          errorText: _error,
          onChanged: (_) => setState(() => _error = null),
        ),
        if (usd && typed != null) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            '= ${formatPeso(toPesoCentavos(typed, rate))} at '
            '${formatPeso(rate)} per \$1',
            style: theme.textTheme.bodyMedium,
          ),
        ],
        const SizedBox(height: 8),
        Text(
          'A transfer is not income or spending. Your total stays the same.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _saving ? null : _submit,
          style:
              FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          child: const Text('Move'),
        ),
      ]);
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: children,
        ),
      ),
    );
  }
}

/// Put money back into [fund]: defaults to what is owed, from Cash. When
/// something is owed, also offers "Keep it" (stop counting it as owed).
Future<void> showPutBackDialog(BuildContext context, Bill fund) async {
  final state = AppScope.read(context);
  final owed = state.fundOf(fund).owed;
  final result = await showDialog<_PutBack>(
    context: context,
    builder: (_) => _PutBackDialog(fund: fund, owed: owed),
  );
  if (result == null || !context.mounted) return;
  try {
    if (result.keep) {
      await state.keepTaken(fund);
      if (!context.mounted) return;
      showMessage(context, 'Okay. ${fund.name} no longer counts it as owed.');
      return;
    }
    await state.putBackToSavings(fund,
        amount: result.amount, from: result.from);
    if (!context.mounted) return;
    showMessage(context, 'Put ${formatPeso(result.amount)} back to ${fund.name}');
  } on ActionNotAllowed catch (e) {
    if (!context.mounted) return;
    showMessage(context, e.message);
  } catch (e) {
    if (!context.mounted) return;
    showMessage(context, 'Could not save: $e');
  }
}

class _PutBack {
  const _PutBack({this.amount = 0, this.from, this.keep = false});
  final int amount;
  final int? from;
  final bool keep;
}

class _PutBackDialog extends StatefulWidget {
  const _PutBackDialog({required this.fund, required this.owed});

  final Bill fund;
  final int owed;

  @override
  State<_PutBackDialog> createState() => _PutBackDialogState();
}

class _PutBackDialogState extends State<_PutBackDialog> {
  final TextEditingController _amount = TextEditingController();
  int _from = _cash;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.owed > 0) _amount.text = centavosToInput(widget.owed);
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _submit() {
    final v = parseCentavos(_amount.text);
    if (v == null || v <= 0) {
      setState(() => _error = 'Enter an amount');
      return;
    }
    Navigator.of(context)
        .pop(_PutBack(amount: v, from: _accountFromPick(_from)));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final accounts = _accountChoices(state);
    return AlertDialog(
      title: Text('Put back to ${widget.fund.name}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (widget.owed > 0) ...<Widget>[
              Text('You owe it ${formatPeso(widget.owed)}.'),
              const SizedBox(height: 16),
            ],
            PickerField(
              label: 'From',
              hint: 'Choose',
              value: _from,
              choices: accounts,
              onChanged: (v) => setState(() => _from = v ?? _cash),
            ),
            const SizedBox(height: 12),
            AmountField(
              controller: _amount,
              autofocus: widget.owed <= 0,
              errorText: _error,
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        if (widget.owed > 0)
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(const _PutBack(keep: true)),
            child: const Text('Keep it'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Put back')),
      ],
    );
  }
}

/// Settings and Your money: how many pesos one US dollar is.
Future<void> showUsdRateDialog(BuildContext context) async {
  final prefs = PrefsScope.read(context);
  final controller =
      TextEditingController(text: centavosToInput(prefs.usdRate));
  final rate = await showDialog<int>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Dollar rate'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text('Pesos for \$1. Dollar accounts like Wise use this to '
              'show their balance in pesos and to convert what you type.'),
          const SizedBox(height: 16),
          AmountField(controller: controller, label: 'Pesos per \$1'),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final v = parseCentavos(controller.text);
            if (v == null || v <= 0) return;
            Navigator.of(dialogContext).pop(v);
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );
  if (rate == null) return;
  await prefs.setUsdRate(rate);
}
