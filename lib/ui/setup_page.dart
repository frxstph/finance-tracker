import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/bill_schedule.dart';
import '../domain/models.dart';
import '../domain/money.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'widgets/coin_pal.dart';
import 'widgets/dialogs.dart';
import 'widgets/save_pulse.dart';

/// The 3-step setup for new books: money you have now, monthly income,
/// monthly bills. Every step can be left empty; Skip closes it.
Future<void> showSetupPage(BuildContext context) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => const _SetupPage(),
    ),
  );
}

/// One editable row: a name, an amount and (for income and bills) a day.
class _Row {
  _Row({String name = '', this.accountId, this.fixedName = false, this.day = 15})
      : name = TextEditingController(text: name);

  final TextEditingController name;
  final TextEditingController amount = TextEditingController();

  /// An account that already exists (copied from other books); null for
  /// Cash or a new one.
  final int? accountId;

  /// Cash and existing accounts keep their name.
  final bool fixedName;
  int day;

  int get value => parseCentavos(amount.text) ?? 0;

  void dispose() {
    name.dispose();
    amount.dispose();
  }
}

class _SetupPage extends StatefulWidget {
  const _SetupPage();

  @override
  State<_SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<_SetupPage> {
  final PageController _pages = PageController();
  int _step = 0;
  bool _saving = false;
  List<_Row>? _money;
  final List<_Row> _incomes = <_Row>[_Row(name: 'Salary')];
  final List<_Row> _bills = <_Row>[_Row(name: 'Rent', day: 5)];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _money ??= <_Row>[
      _Row(name: 'Cash', fixedName: true),
      for (final a in AppScope.read(context).accounts)
        if (a.id != null) _Row(name: a.name, accountId: a.id, fixedName: true),
    ];
  }

  @override
  void dispose() {
    _pages.dispose();
    for (final r in <_Row>[...?_money, ..._incomes, ..._bills]) {
      r.dispose();
    }
    super.dispose();
  }

  void _next() {
    FocusScope.of(context).unfocus();
    if (_step == 2) {
      _finish();
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _step++);
    _pages.animateToPage(
      _step,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  void _back() {
    if (_step == 0) return;
    setState(() => _step--);
    _pages.animateToPage(
      _step,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _finish() async {
    if (_saving) return;
    setState(() => _saving = true);
    final state = AppScope.read(context);
    try {
      // 1. Money now: new accounts first, then a count for each amount.
      for (final r in _money!) {
        final name = r.name.text.trim();
        int? id = r.accountId;
        if (!r.fixedName) {
          if (name.isEmpty) continue;
          await state.saveAccount(PayAccount(name: name));
          id = state.accounts
              .lastWhere((a) => a.name == name, orElse: () => state.accounts.last)
              .id;
        }
        if (r.value > 0) await state.countAccount(id, r.value);
      }
      // 2. Monthly income.
      for (final r in _incomes) {
        final name = r.name.text.trim();
        if (name.isEmpty || r.value <= 0) continue;
        await state.saveIncome(
            IncomeSource(name: name, amount: r.value, day: r.day));
      }
      // 3. Monthly bills, due on their day.
      final now = DateTime.now();
      for (final r in _bills) {
        final name = r.name.text.trim();
        if (name.isEmpty || r.value <= 0) continue;
        final bill = Bill(name: name, amount: r.value);
        await state.saveBill(bill.copyWith(
            startDate:
                startDateForDueDay(bill, r.day, state.allEntries, now)));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, 'Could not save: $e');
      return;
    }
    if (!mounted) return;
    HapticFeedback.lightImpact();
    showSavePulse(context);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
                child: Row(
                  children: <Widget>[
                    for (var i = 0; i < 3; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        margin: const EdgeInsets.only(right: 6),
                        width: i == _step ? 24 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: i <= _step
                              ? scheme.primary
                              : scheme.outlineVariant,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    const Spacer(),
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => Navigator.of(context).pop(),
                      child: const Text('Skip'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: PageView(
                  controller: _pages,
                  physics: const NeverScrollableScrollPhysics(),
                  children: <Widget>[
                    _step1(context),
                    _rowsStep(
                      context,
                      step: 2,
                      title: 'When does money come in?',
                      message: 'Your salary, or any money you get every '
                          'month, and the day it usually comes.',
                      rows: _incomes,
                      namePlaceholder: 'Salary',
                      addLabel: 'Add another income',
                    ),
                    _rowsStep(
                      context,
                      step: 3,
                      title: 'Which bills do you pay every month?',
                      message: 'Rent, electricity, internet, phone. Add the '
                          'day each one is due.',
                      rows: _bills,
                      namePlaceholder: 'Electricity',
                      addLabel: 'Add another bill',
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Column(
                  children: <Widget>[
                    Text(
                      const <String>[
                        'Next: your monthly income, then your bills.',
                        'Next: your monthly bills.',
                        'You can change all of this later.',
                      ][_step],
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: scheme.onSurface,
                          foregroundColor: scheme.surface,
                        ),
                        onPressed: _saving ? null : _next,
                        child: Text(
                          _step == 2 ? 'Done' : 'Next',
                          style: const TextStyle(
                            fontFamily: displayFont,
                            fontFamilyFallback: fontFallback,
                            fontWeight: FontWeight.w700,
                            fontSize: 18,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, int step, String title, String message,
      {bool mascot = false}) {
    final theme = Theme.of(context);
    return Column(
      children: <Widget>[
        if (mascot) const CoinPal(size: 96),
        const SizedBox(height: 6),
        Text(
          'STEP $step OF 3',
          style: theme.textTheme.labelMedium?.copyWith(
            letterSpacing: 1.2,
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Text(title,
            textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
        const SizedBox(height: 6),
        Text(
          message,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _amountField(_Row r) => SizedBox(
        width: 120,
        child: TextField(
          controller: r.amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textAlign: TextAlign.end,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: '₱0',
            isDense: true,
          ),
        ),
      );

  Widget _step1(BuildContext context) {
    final theme = Theme.of(context);
    final rows = _money!;
    final total = rows.fold<int>(0, (s, r) => s + r.value);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      children: <Widget>[
        _header(
          context,
          1,
          'How much money do you have right now?',
          'Count your cash and check your apps. A rough number is fine; you '
              'can fix it later.',
          mascot: true,
        ),
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              for (var i = 0; i < rows.length; i++) ...<Widget>[
                if (i > 0) const Divider(height: 1, indent: 16),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: rows[i].fixedName
                            ? Text(rows[i].name.text,
                                style: theme.textTheme.titleMedium)
                            : TextField(
                                controller: rows[i].name,
                                textCapitalization: TextCapitalization.words,
                                decoration: const InputDecoration(
                                  hintText: 'GCash, BPI…',
                                  isDense: true,
                                ),
                              ),
                      ),
                      const SizedBox(width: 12),
                      _amountField(rows[i]),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => rows.add(_Row())),
            icon: const Icon(Icons.add),
            label: const Text('Add another account'),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text('Total',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
              ),
              Text(
                formatPeso(total),
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: tabularFigures,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _rowsStep(
    BuildContext context, {
    required int step,
    required String title,
    required String message,
    required List<_Row> rows,
    required String namePlaceholder,
    required String addLabel,
  }) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      children: <Widget>[
        _header(context, step, title, message, mascot: true),
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              for (var i = 0; i < rows.length; i++) ...<Widget>[
                if (i > 0) const Divider(height: 1, indent: 16),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: rows[i].name,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(
                            hintText: namePlaceholder,
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _amountField(rows[i]),
                      const SizedBox(width: 4),
                      _DayButton(
                        day: rows[i].day,
                        onChanged: (d) => setState(() => rows[i].day = d),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => rows.add(_Row())),
            icon: const Icon(Icons.add),
            label: Text(addLabel),
          ),
        ),
      ],
    );
  }
}

/// "15th ▾": picks the day of the month.
class _DayButton extends StatelessWidget {
  const _DayButton({required this.day, required this.onChanged});

  final int day;
  final ValueChanged<int> onChanged;

  static String _ordinal(int d) {
    if (d >= 11 && d <= 13) return '${d}th';
    return switch (d % 10) {
      1 => '${d}st',
      2 => '${d}nd',
      3 => '${d}rd',
      _ => '${d}th',
    };
  }

  Future<void> _pick(BuildContext context) async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text('Which day of the month?',
                  style: Theme.of(sheetContext).textTheme.titleMedium),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 7,
                shrinkWrap: true,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
                physics: const NeverScrollableScrollPhysics(),
                children: <Widget>[
                  for (var d = 1; d <= 31; d++)
                    d == day
                        ? FilledButton(
                            style: FilledButton.styleFrom(
                                padding: EdgeInsets.zero),
                            onPressed: () => Navigator.of(sheetContext).pop(d),
                            child: Text('$d'),
                          )
                        : OutlinedButton(
                            style: OutlinedButton.styleFrom(
                                padding: EdgeInsets.zero),
                            onPressed: () => Navigator.of(sheetContext).pop(d),
                            child: Text('$d'),
                          ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: () => _pick(context),
      style: TextButton.styleFrom(
        minimumSize: const Size(64, 44),
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(_ordinal(day)),
          const Icon(Icons.arrow_drop_down, size: 20),
        ],
      ),
    );
  }
}
