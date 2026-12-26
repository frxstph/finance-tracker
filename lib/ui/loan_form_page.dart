import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/dates.dart';
import '../domain/models.dart';
import '../domain/money.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'widgets/account_chips.dart';
import 'widgets/amount_field.dart';
import 'widgets/dialogs.dart';
import 'widgets/photo_section.dart';

/// Opens the form to add a new loan, optionally filled in with a total and
/// a number of monthly payments (from the loan calculator).
Future<void> showNewLoanForm(BuildContext context,
    {int? principal, int? months}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) =>
          LoanFormPage(initialPrincipal: principal, initialMonths: months),
    ),
  );
}

/// Opens the form to edit [loan].
Future<void> showEditLoanForm(BuildContext context, Loan loan) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => LoanFormPage(existing: loan),
    ),
  );
}

/// Add or edit a loan: one-time or installment, who it's from, the total,
/// when it's paid back, and (for a new loan) which account the money went
/// into.
class LoanFormPage extends StatefulWidget {
  const LoanFormPage({
    super.key,
    this.existing,
    this.initialPrincipal,
    this.initialMonths,
  });

  final Loan? existing;

  /// Pre-fills a new loan's total owed, in centavos.
  final int? initialPrincipal;

  /// Pre-fills a new loan as an installment over this many months.
  final int? initialMonths;

  @override
  State<LoanFormPage> createState() => _LoanFormPageState();
}

class _LoanFormPageState extends State<LoanFormPage> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _amount = TextEditingController();
  final TextEditingController _months = TextEditingController();
  final TextEditingController _dueDay = TextEditingController();
  String? _dueDayError;
  LoanPlan _plan = LoanPlan.full;
  String _startMonth = monthKey(addMonths(DateTime.now(), 1));
  bool _addToCash = true;

  /// Where a new loan's money went; null = Cash.
  int? _accountId;
  PhotoChange _photoChange = PhotoChange.keep;
  String? _newPhotoPath;
  bool _saving = false;
  String? _nameError;
  String? _amountError;
  String? _monthsError;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final p = widget.initialPrincipal;
    if (widget.existing == null && p != null && p > 0) {
      _amount.text = centavosToInput(p);
    }
    final m = widget.initialMonths;
    if (widget.existing == null && m != null && m > 0) {
      _plan = LoanPlan.monthly;
      _months.text = '$m';
    }
    final l = widget.existing;
    if (l != null) {
      _name.text = l.name;
      _amount.text = centavosToInput(l.principal);
      _plan = l.plan;
      _months.text = l.plan == LoanPlan.monthly ? '${l.months}' : '';
      _startMonth = l.startMonth;
      _dueDay.text = l.dueDay == null ? '' : '${l.dueDay}';
      _addToCash = false;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _months.dispose();
    _dueDay.dispose();
    super.dispose();
  }

  int? get _parsedMonths {
    final n = int.tryParse(_months.text.trim());
    if (n == null || n < 1 || n > 600) return null;
    return n;
  }

  void _shiftMonth(int by) {
    setState(() {
      _startMonth = monthKey(addMonths(parseMonthKey(_startMonth), by));
    });
  }

  /// One-time: the exact day to pay by, or null for any day of the month.
  DateTime? get _payBy {
    final day = int.tryParse(_dueDay.text.trim());
    if (day == null || day < 1 || day > 31) return null;
    return dayInMonth(parseMonthKey(_startMonth), day);
  }

  Future<void> _pickPayBy() async {
    final now = DateTime.now();
    final month = parseMonthKey(_startMonth);
    final initial = _payBy ?? (month.isAfter(now) ? month : now);
    final first = DateTime(now.year - 5);
    final last = DateTime(now.year + 30, 12, 31);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: initial.isBefore(first) ? initial : first,
      lastDate: initial.isAfter(last) ? initial : last,
      helpText: 'Pay by',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _startMonth = monthKey(picked);
      _dueDay.text = '${picked.day}';
      _dueDayError = null;
    });
  }

  /// Installment: "₱1,250 a month, Jan 2027 to Jun 2027", or null when not
  /// computable yet.
  String? _preview() {
    if (_plan == LoanPlan.full) return null;
    final amount = parseCentavos(_amount.text);
    if (amount == null || amount <= 0) return null;
    final n = _parsedMonths;
    if (n == null) return null;
    final probe = Loan(
      name: '',
      principal: amount,
      created: todayKey(),
      plan: LoanPlan.monthly,
      months: n,
      startMonth: _startMonth,
    );
    final last = monthKey(addMonths(parseMonthKey(_startMonth), n - 1));
    final span = n == 1
        ? shortMonthLabel(_startMonth)
        : '${shortMonthLabel(_startMonth)} to ${shortMonthLabel(last)}';
    return '${formatPeso(probe.installment)} a month, $span';
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    final amount = parseCentavos(_amount.text);
    final months = _plan == LoanPlan.full ? 1 : _parsedMonths;
    // A day typed wrong under Installment has no field to fix it in here.
    final dueText = _plan == LoanPlan.full && _payBy == null
        ? ''
        : _dueDay.text.trim();
    final dueDay = dueText.isEmpty ? null : int.tryParse(dueText);
    final dueOk =
        dueText.isEmpty || (dueDay != null && dueDay >= 1 && dueDay <= 31);
    setState(() {
      _dueDayError = dueOk ? null : 'Enter a day from 1 to 31, or leave empty';
      _nameError = name.isEmpty ? 'Enter a name' : null;
      _amountError =
          amount == null || amount <= 0 ? 'Enter an amount above ₱0' : null;
      _monthsError = months == null ? 'Enter how many months' : null;
    });
    if (name.isEmpty ||
        amount == null ||
        amount <= 0 ||
        months == null ||
        !dueOk) {
      return;
    }

    final state = AppScope.read(context);
    final existing = widget.existing;
    final loan = existing == null
        ? Loan(
            name: name,
            principal: amount,
            created: todayKey(),
            plan: _plan,
            months: months,
            startMonth: _startMonth,
            dueDay: dueDay,
          )
        : existing.copyWith(
            dueDay: dueDay,
            clearDueDay: dueDay == null,
            name: name,
            principal: amount,
            plan: _plan,
            months: months,
            startMonth: _startMonth,
          );

    setState(() => _saving = true);
    try {
      await state.saveLoan(
        loan,
        addToCash: !_isEditing && _addToCash,
        accountId: _accountId,
        photoChange: _photoChange,
        newPhotoPath: _newPhotoPath,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, 'Could not save: $e');
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  File? _previewFile(AppState state) {
    switch (_photoChange) {
      case PhotoChange.replace:
        final path = _newPhotoPath;
        return path == null ? null : File(path);
      case PhotoChange.remove:
        return null;
      case PhotoChange.keep:
        final l = widget.existing;
        return l == null ? null : state.loanPhotoFile(l);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = AppScope.of(context);
    final preview = _preview();
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit loan' : 'New loan'),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: _saving ? null : _save,
              child: const Text('Save'),
            ),
          ),
        ],
      ),
      body: SafeArea(top: false, child: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text('How will you pay it back?', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: <Widget>[
              for (final p in LoanPlan.values)
                ChoiceChip(
                  label: Text(p.label),
                  selected: _plan == p,
                  onSelected: (_) => setState(() {
                    _plan = p;
                    _monthsError = null;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            autofocus: !_isEditing,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: 'Name',
              hintText: 'Who or what the loan is from',
              errorText: _nameError,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          AmountField(
            controller: _amount,
            label: 'Total owed',
            errorText: _amountError,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
          ),
          if (_plan == LoanPlan.full) ...<Widget>[
            const SizedBox(height: 16),
            _PayByField(
              text: _payBy == null
                  ? 'Any day in ${monthLabel(parseMonthKey(_startMonth))}'
                  : dayLabel(_payBy!),
              onTap: _pickPayBy,
              onClear:
                  _payBy == null ? null : () => setState(_dueDay.clear),
            ),
          ] else ...<Widget>[
            const SizedBox(height: 16),
            TextField(
              controller: _months,
              keyboardType: TextInputType.number,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
              ],
              decoration: InputDecoration(
                labelText: 'Number of months',
                errorText: _monthsError,
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),
            _MonthPicker(
              label: 'First payment',
              month: _startMonth,
              onPrevious: () => _shiftMonth(-1),
              onNext: () => _shiftMonth(1),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _dueDay,
              keyboardType: TextInputType.number,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(2),
              ],
              decoration: InputDecoration(
                labelText: 'Due day of the month (optional)',
                hintText: '5',
                helperText: 'Used to place payments in the right week',
                errorText: _dueDayError,
                border: const OutlineInputBorder(),
              ),
            ),
            if (preview != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                preview,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontFeatures: tabularFigures,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
          if (!_isEditing) ...<Widget>[
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _addToCash,
              onChanged: (v) => setState(() => _addToCash = v),
              title: const Text('Add this money to my balance'),
              subtitle: const Text(
                  'Turn off if you got an item instead of money, or if the '
                  'loan is from before you used the app.'),
            ),
            if (_addToCash && state.accounts.isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text('Into', style: theme.textTheme.bodySmall),
              const SizedBox(height: 6),
              AccountChips(
                selected: _accountId,
                onSelected: (id) => setState(() => _accountId = id),
              ),
            ],
          ],
          const SizedBox(height: 16),
          PhotoSection(
            file: _previewFile(state),
            addLabel: 'Add photo of agreement',
            onPicked: (path) {
              if (!mounted) return;
              setState(() {
                _photoChange = PhotoChange.replace;
                _newPhotoPath = path;
              });
            },
            onRemove: () => setState(() {
              _photoChange = PhotoChange.remove;
              _newPhotoPath = null;
            }),
          ),
        ],
      )),
    );
  }
}

/// "Pay by": a date that looks like the other boxes. Tap to pick a day; the
/// x goes back to any day that month.
class _PayByField extends StatelessWidget {
  const _PayByField({
    required this.text,
    required this.onTap,
    required this.onClear,
  });

  final String text;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: 'Pay by',
            border: const OutlineInputBorder(),
            suffixIcon: onClear == null
                ? const Icon(Icons.event_outlined)
                : IconButton(
                    tooltip: 'Any day that month',
                    icon: const Icon(Icons.close),
                    onPressed: onClear,
                  ),
          ),
          child: Text(text, style: Theme.of(context).textTheme.bodyLarge),
        ),
      ),
    );
  }
}

class _MonthPicker extends StatelessWidget {
  const _MonthPicker({
    required this.label,
    required this.month,
    required this.onPrevious,
    required this.onNext,
  });

  final String label;
  final String month;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      ),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: 'Previous month',
            icon: const Icon(Icons.chevron_left),
            onPressed: onPrevious,
          ),
          Expanded(
            child: Text(
              monthLabel(parseMonthKey(month)),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          IconButton(
            tooltip: 'Next month',
            icon: const Icon(Icons.chevron_right),
            onPressed: onNext,
          ),
        ],
      ),
    );
  }
}
