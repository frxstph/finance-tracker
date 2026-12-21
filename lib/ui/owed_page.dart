import 'package:flutter/material.dart';

import '../domain/bulk_import.dart' show shortDayLabel;
import '../domain/dates.dart';
import '../domain/models.dart';
import '../domain/money.dart';
import '../state/app_state.dart';
import 'entry_detail_page.dart';
import 'loan_form_page.dart';
import 'loans_page.dart';
import 'money_sheets.dart';
import 'theme.dart';
import 'widgets/amount_field.dart';
import 'widgets/dialogs.dart';
import 'widgets/entry_tile.dart';
import 'widgets/month_switcher.dart';
import 'widgets/parallax_header.dart';
import 'widgets/tab_scroll.dart';

/// Which side of Owed is showing, so the Add button knows what to add.
final ValueNotifier<bool> owedShowsToMe = ValueNotifier<bool>(false);

/// The Owed tab: "I owe" (loans, people you borrowed from, money owed back
/// to your own savings) and "Owed to me" (money you lent, jobs you're
/// waiting to be paid for).
class OwedPage extends StatelessWidget {
  const OwedPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: owedShowsToMe,
      builder: (context, toMe, _) {
        return TabScroll(
          tab: 3,
          builder: (scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
          children: <Widget>[
            ParallaxHeader(child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: SegmentedButton<bool>(
                segments: const <ButtonSegment<bool>>[
                  ButtonSegment<bool>(value: false, label: FittedBox(fit: BoxFit.scaleDown, child: Text('I owe', maxLines: 1, softWrap: false))),
                  ButtonSegment<bool>(value: true, label: FittedBox(fit: BoxFit.scaleDown, child: Text('Owed to me', maxLines: 1, softWrap: false))),
                ],
                selected: <bool>{toMe},
                showSelectedIcon: false,
                onSelectionChanged: (v) => owedShowsToMe.value = v.first,
              ),
            )),
            const SizedBox(height: 12),
            if (toMe) const _OwedToMe() else const _IOwe(),
          ],
        ),
        );
      },
    );
  }
}

class _Total extends StatelessWidget {
  const _Total({
    required this.label,
    required this.amount,
    required this.detail,
    required this.color,
  });

  final String label;
  final int amount;
  final String detail;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              formatPeso(amount),
              maxLines: 1,
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: amount > 0 ? color : null,
                fontFeatures: tabularFigures,
              ),
            ),
          ),
          Text(detail, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
        ],
      ),
    );
  }
}

Widget _heading(BuildContext context, String text, {String? aside}) {
  final theme = Theme.of(context);
  return Padding(
    padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
    child: Text.rich(
      TextSpan(
        text: text,
        style: theme.textTheme.titleMedium,
        children: <InlineSpan>[
          if (aside != null)
            TextSpan(
              text: ' · $aside',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
        ],
      ),
    ),
  );
}

String _count(int n, String one, String many) => '$n ${n == 1 ? one : many}';

class _IOwe extends StatelessWidget {
  const _IOwe();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final openLoans =
        state.loans.where((l) => state.loanBalanceOf(l) > 0).length;
    final people = state.openDebts(toMe: false);
    final settled = state.settledDebts(toMe: false);
    final funds = state.fundsOwed;
    final total = state.loansOwed + state.iOwePeople;
    final parts = <String>[
      if (openLoans > 0) _count(openLoans, 'loan', 'loans'),
      if (people.isNotEmpty) _count(people.length, 'person', 'people'),
    ];
    final nothing = state.loans.isEmpty && people.isEmpty && funds.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _Total(
          label: 'You owe',
          amount: total,
          detail: parts.isEmpty ? 'Nothing right now' : parts.join(' · '),
          color: debtColor(context),
        ),
        if (nothing)
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 8, 4, 8),
            child: Text('Add a loan, or someone you borrowed from, with the '
                'Add button.'),
          ),
        if (openLoans > 0) ...<Widget>[
          _heading(context, 'Loans'),
          const MonthSwitcher(),
          const LoanCards(),
        ],
        if (people.isNotEmpty) ...<Widget>[
          _heading(context, 'People'),
          for (final d in people) _DebtRow(debt: d),
        ],
        if (funds.isNotEmpty) ...<Widget>[
          _heading(context, 'Your savings', aside: 'not in the total'),
          for (final f in funds)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: _Letter(f.name),
              title: Text(f.name),
              subtitle: const Text('Taken from savings'),
              trailing: _AmountAndAction(
                amount: state.fundOf(f).owed,
                color: debtColor(context),
                action: 'Put back',
                onPressed: () => showPutBackDialog(context, f),
              ),
              onTap: () => showPutBackDialog(context, f),
            ),
        ],
        const SizedBox(height: 8),
        const PaidOffLoans(),
        if (settled.isNotEmpty) _Settled(debts: settled, title: 'Paid back'),
      ],
    );
  }
}

class _OwedToMe extends StatelessWidget {
  const _OwedToMe();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final open = state.openDebts(toMe: true);
    final lent = open.where((d) => d.kind == DebtKind.lent).toList();
    final jobs = open.where((d) => d.kind == DebtKind.job).toList();
    final settled = state.settledDebts(toMe: true);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _Total(
          label: 'Owed to you',
          amount: state.owedToMe,
          detail: open.isEmpty
              ? 'Nothing to collect'
              : '${open.length} still to collect',
          color: incomeColor(context),
        ),
        if (open.isEmpty && settled.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 8, 4, 8),
            child: Text('Money you lent, or a job you are waiting to be paid '
                'for. Add one with the Add button.'),
          ),
        if (lent.isNotEmpty) ...<Widget>[
          _heading(context, 'Lent money'),
          for (final d in lent) _DebtRow(debt: d),
        ],
        if (jobs.isNotEmpty) ...<Widget>[
          _heading(context, 'Waiting for payment'),
          for (final d in jobs) _DebtRow(debt: d),
        ],
        if (open.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
              "Lent money coming back isn't income. A job paying you is.",
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        if (settled.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          _Settled(debts: settled, title: 'Collected'),
        ],
      ],
    );
  }
}

class _Letter extends StatelessWidget {
  const _Letter(this.name);

  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final letter = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return CircleAvatar(
      radius: 18,
      backgroundColor: theme.colorScheme.surfaceContainerHighest,
      foregroundColor: theme.colorScheme.onSurface,
      child: Text(letter,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
    );
  }
}

class _AmountAndAction extends StatelessWidget {
  const _AmountAndAction({
    required this.amount,
    required this.color,
    required this.action,
    required this.onPressed,
  });

  final int amount;
  final Color? color;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Text(
          formatPeso(amount),
          style: theme.textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w600,
            color: color,
            fontFeatures: tabularFigures,
          ),
        ),
        InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Text(
              action,
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

String _actionFor(Debt d) {
  switch (d.kind) {
    case DebtKind.lent:
    case DebtKind.job:
      return 'Collect';
    case DebtKind.borrowed:
      return 'Pay back';
    case DebtKind.later:
      return 'Pay';
  }
}

/// "Lent Dec 10 · ₱500 of ₱2,500 back", "Due Dec 30 · counts as income".
String _subline(AppState state, Debt d) {
  final started = isValidDateKey(d.created)
      ? shortDayLabel(parseDateKey(d.created))
      : d.created;
  final paid = state.debtPaidOf(d);
  final parts = <String>[];
  switch (d.kind) {
    case DebtKind.lent:
      parts.add('Lent $started');
    case DebtKind.job:
      parts.add('Since $started');
    case DebtKind.borrowed:
      parts.add('Borrowed $started');
    case DebtKind.later:
      parts.add('Pay later · $started');
  }
  if (paid > 0) {
    parts.add('${formatPeso(paid)} of ${formatPeso(d.amount)} '
        '${d.kind.toMe ? 'back' : 'paid'}');
  }
  final due = d.dueDate;
  if (due != null && isValidDateKey(due)) {
    parts.add('due ${shortDayLabel(parseDateKey(due))}');
  }
  if (d.kind == DebtKind.job && paid == 0) parts.add('counts as income');
  return parts.join(' · ');
}

class _DebtRow extends StatelessWidget {
  const _DebtRow({required this.debt});

  final Debt debt;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: _Letter(debt.name),
      title: Text(debt.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(_subline(state, debt)),
      trailing: _AmountAndAction(
        amount: state.debtLeftOf(debt),
        color: debt.kind.toMe ? null : debtColor(context),
        action: _actionFor(debt),
        onPressed: () => showPayDebtDialog(context, debt),
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => DebtPage(debtId: debt.id)),
      ),
    );
  }
}

class _Settled extends StatelessWidget {
  const _Settled({required this.debts, required this.title});

  final List<Debt> debts;
  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = debts.fold<int>(0, (sum, d) => sum + d.amount);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text('$title · ${debts.length}',
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600)),
        subtitle: Text('${formatPeso(total)} settled',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        children: <Widget>[
          for (final d in debts)
            ListTile(
              title: Text(d.name),
              subtitle: Text(d.kind.label),
              trailing: Text(formatPeso(d.amount),
                  style: theme.textTheme.bodyLarge
                      ?.copyWith(fontFeatures: tabularFigures)),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                    builder: (_) => DebtPage(debtId: d.id)),
              ),
            ),
        ],
      ),
    );
  }
}

/// One person or job: what's left, every payment, and delete.
class DebtPage extends StatelessWidget {
  const DebtPage({super.key, required this.debtId});

  final int? debtId;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final debt = state.debtById(debtId);
    if (debt == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('This no longer exists.')),
      );
    }
    final theme = Theme.of(context);
    final left = state.debtLeftOf(debt);
    final entries = state.entriesOfDebt(debt);
    return Scaffold(
      appBar: AppBar(
        title: Text(debt.name),
        actions: <Widget>[
          IconButton(
            tooltip: 'Delete',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await confirm(
                context,
                title: 'Delete ${debt.name}?',
                message: entries.isEmpty
                    ? 'It will be removed from Owed.'
                    : 'It and its ${entries.length} '
                        '${entries.length == 1 ? 'entry' : 'entries'} will '
                        'be removed, and your balances will change back.',
                confirmLabel: 'Delete',
                destructive: true,
              );
              if (!ok || !context.mounted) return;
              final nav = Navigator.of(context);
              await state.deleteDebt(debt);
              nav.pop();
            },
          ),
        ],
      ),
      body: SafeArea(top: false, child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: <Widget>[
          ParallaxHeader(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(debt.kind.label, style: theme.textTheme.bodyMedium),
                const SizedBox(height: 4),
                Text(
                  left > 0 ? '${formatPeso(left)} left' : 'Settled',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: tabularFigures,
                  ),
                ),
                Text('of ${formatPeso(debt.amount)} · ${_subline(state, debt)}',
                    style: theme.textTheme.bodyMedium),
                const SizedBox(height: 12),
                if (left > 0)
                  FilledButton.tonal(
                    onPressed: () => showPayDebtDialog(context, debt),
                    child: Text(_actionFor(debt)),
                  ),
              ],
            ),
          )),
          if (entries.isNotEmpty) ...<Widget>[
            const Divider(height: 24),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text('History', style: theme.textTheme.titleMedium),
            ),
            for (final e in entries)
              EntryTile(
                entry: e,
                onTap: () {
                  final id = e.id;
                  if (id == null) return;
                  Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => EntryDetailPage(entryId: id)));
                },
              ),
          ],
        ],
      )),
    );
  }
}

/// Collect from, or pay back, [debt]: amount (what's left by default) and
/// which account.
Future<void> showPayDebtDialog(BuildContext context, Debt debt) async {
  final state = AppScope.read(context);
  final result = await showDialog<(int, int?)>(
    context: context,
    builder: (_) => _PayDebtDialog(debt: debt, left: state.debtLeftOf(debt)),
  );
  if (result == null || !context.mounted) return;
  try {
    await state.payDebt(debt, amount: result.$1, accountId: result.$2);
    if (!context.mounted) return;
    showMessage(
        context,
        debt.kind.toMe
            ? 'Collected ${formatPeso(result.$1)} from ${debt.name}'
            : 'Paid ${formatPeso(result.$1)} to ${debt.name}');
  } on ActionNotAllowed catch (e) {
    if (!context.mounted) return;
    showMessage(context, e.message);
  } catch (e) {
    if (!context.mounted) return;
    showMessage(context, 'Could not save: $e');
  }
}

Widget _accountChips(
  AppState state, {
  required int? selected,
  required ValueChanged<int?> onSelected,
}) {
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

class _PayDebtDialog extends StatefulWidget {
  const _PayDebtDialog({required this.debt, required this.left});

  final Debt debt;
  final int left;

  @override
  State<_PayDebtDialog> createState() => _PayDebtDialogState();
}

class _PayDebtDialogState extends State<_PayDebtDialog> {
  final TextEditingController _amount = TextEditingController();
  int? _account;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.left > 0) _amount.text = centavosToInput(widget.left);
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
    Navigator.of(context).pop((v, _account));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final d = widget.debt;
    final toMe = d.kind.toMe;
    return AlertDialog(
      title: Text(toMe ? 'Collect from ${d.name}' : '${_actionFor(d)} ${d.name}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('${formatPeso(widget.left)} left. Part of it is fine.'),
            const SizedBox(height: 16),
            AmountField(
              controller: _amount,
              errorText: _error,
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) => _submit(),
            ),
            if (state.accounts.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Text(toMe ? 'Into' : 'From',
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 6),
              _accountChips(state,
                  selected: _account,
                  onSelected: (id) => setState(() => _account = id)),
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

/// The Owed tab's Add button: someone who owes you, or (on I owe) a loan,
/// someone you borrowed from, or something to pay later.
Future<void> showAddOwedSheet(BuildContext context, {required bool toMe}) async {
  final openLoan = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _AddDebtSheet(toMe: toMe),
  );
  if (openLoan == true && context.mounted) await showNewLoanForm(context);
}

class _AddDebtSheet extends StatefulWidget {
  const _AddDebtSheet({required this.toMe});

  final bool toMe;

  @override
  State<_AddDebtSheet> createState() => _AddDebtSheetState();
}

class _AddDebtSheetState extends State<_AddDebtSheet> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _amount = TextEditingController();
  late DebtKind _kind = widget.toMe ? DebtKind.lent : DebtKind.borrowed;
  int? _account;
  DateTime? _due;
  String? _nameError;
  String? _amountError;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  String get _explain {
    switch (_kind) {
      case DebtKind.lent:
        return "Money left your account. Getting it back isn't income.";
      case DebtKind.job:
        return 'A job or sale. It counts as income when they pay.';
      case DebtKind.borrowed:
        return "Money came in. Paying it back isn't spending.";
      case DebtKind.later:
        return 'Something you got now and pay for later. Paying it counts '
            'as spending.';
    }
  }

  Future<void> _pickDue() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _due ?? now.add(const Duration(days: 14)),
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
    );
    if (picked == null || !mounted) return;
    setState(() => _due = picked);
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    final amount = parseCentavos(_amount.text);
    setState(() {
      _nameError = name.isEmpty ? 'Enter who it is' : null;
      _amountError = amount == null || amount <= 0 ? 'Enter an amount' : null;
    });
    if (_nameError != null || _amountError != null || amount == null) return;
    setState(() => _saving = true);
    try {
      await AppScope.read(context).addDebt(
        Debt(
          name: name,
          kind: _kind,
          amount: amount,
          created: todayKey(),
          dueDate: _due == null ? null : dateKey(_due!),
        ),
        accountId: _kind.movedMoney ? _account : null,
      );
    } on ActionNotAllowed catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _amountError = e.message;
      });
      return;
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, 'Could not save: $e');
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final kinds = widget.toMe
        ? const <DebtKind>[DebtKind.lent, DebtKind.job]
        : const <DebtKind>[DebtKind.borrowed, DebtKind.later];
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(widget.toMe ? 'Add to Owed to me' : 'Add to I owe',
                style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            Text('What is it?', style: theme.textTheme.bodySmall),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: <Widget>[
                for (final k in kinds)
                  ChoiceChip(
                    label: Text(k.label),
                    selected: _kind == k,
                    onSelected: (_) => setState(() => _kind = k),
                  ),
                if (!widget.toMe)
                  ActionChip(
                    avatar: const Icon(Icons.account_balance_outlined, size: 18),
                    label: const Text('A loan'),
                    onPressed: () => Navigator.of(context).pop(true),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(_explain, style: theme.textTheme.bodySmall),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: 'Who',
                hintText: _kind == DebtKind.job
                    ? 'Logo design job'
                    : _kind == DebtKind.later
                        ? 'Sari-sari store'
                        : 'Name',
                errorText: _nameError,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            AmountField(
              controller: _amount,
              errorText: _amountError,
              onChanged: (_) => setState(() => _amountError = null),
            ),
            if (_kind.movedMoney && state.accounts.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Text(_kind == DebtKind.lent ? 'From' : 'Into',
                  style: theme.textTheme.bodySmall),
              const SizedBox(height: 6),
              _accountChips(state,
                  selected: _account,
                  onSelected: (id) => setState(() => _account = id)),
            ],
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_outlined),
              title: Text(_due == null
                  ? (widget.toMe ? 'Pay back by (optional)' : 'Pay by (optional)')
                  : dayLabel(_due!)),
              trailing: _due == null
                  ? null
                  : IconButton(
                      tooltip: 'No date',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => _due = null),
                    ),
              onTap: _pickDue,
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48)),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}
