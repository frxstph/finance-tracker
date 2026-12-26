import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_prefs.dart';
import '../domain/accounts.dart';
import '../domain/dates.dart';
import '../domain/models.dart';
import '../domain/money.dart';
import '../domain/receipt_match.dart';
import '../domain/receipt_parser.dart';
import '../domain/categories.dart';
import '../domain/recent.dart';
import '../domain/receipt_transfer.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'widgets/dialogs.dart';
import 'widgets/photo_section.dart';
import 'widgets/picker_field.dart';
import 'widgets/type_selector.dart';
import 'widgets/save_pulse.dart';
import 'widgets/category_picker.dart';
import 'widgets/keycap_pad.dart';
import '../domain/calc.dart';

/// Full-screen add/edit form. Defaults to a daily spend dated today, so a
/// plain daily spend is: tap Add, type the amount, tap Save.
class QuickAddPage extends StatefulWidget {
  const QuickAddPage({
    super.key,
    this.existing,
    this.copyOf,
    this.initialType,
    this.initialBillId,
    this.initialLoanId,
    this.initialAmount,
    this.scan,
  });

  /// When set, the form edits this entry.
  final Entry? existing;

  /// When set, a new entry starts with this one's details, dated today
  /// (long-press › Copy as new). Its photo is not copied.
  final Entry? copyOf;
  final EntryType? initialType;
  final int? initialBillId;
  final int? initialLoanId;
  final int? initialAmount;

  /// Opened from Scan: the receipt photo and what was read from it. The
  /// screen becomes "Check and save" with those filled in.
  final ScannedReceipt? scan;

  @override
  State<QuickAddPage> createState() => _QuickAddPageState();
}

class _QuickAddPageState extends State<QuickAddPage> {
  final TextEditingController _amount = TextEditingController();
  final TextEditingController _note = TextEditingController();
  EntryType _type = EntryType.daily;
  int? _billId;
  int? _loanId;
  int? _incomeId;

  /// Where the money came from or went into; null = Cash.
  int? _accountId;

  /// The account was picked for you (the one you used last for this type)
  /// and you haven't changed it.
  bool _accountAuto = false;
  bool _usualDone = false;

  /// The account was read from the receipt and not changed since.
  bool _accountFromReceipt = false;

  /// Expense category for daily and one-time spends. While [_categoryAuto],
  /// it follows the note ("Jollibee" → Food).
  ExpenseCategory? _category;
  bool _categoryAuto = true;
  bool _categoryInit = false;

  bool get _isSpend =>
      _type == EntryType.daily || _type == EntryType.oneTime;

  void _followNote() {
    if (!_categoryAuto || !mounted) return;
    final next = AppScope.read(context).suggestCategory(_note.text);
    setState(() => _category = next);
  }

  /// The "Again?" chip you tapped, by note.
  String? _againNote;

  /// Typing the amount in dollars (only for a dollar account).
  bool _usd = false;
  DateTime _date = DateTime.now();
  PhotoChange _photoChange = PhotoChange.keep;
  String? _newPhotoPath;
  String? _amountError;
  String? _pickError;
  bool _saving = false;

  /// The amount text the form filled in by itself (from a bill or loan).
  /// While the field still shows it, picking another bill or loan replaces
  /// it; once you type your own amount, it's left alone.
  String? _autoAmountText;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _type = e.type;
      _amount.text = centavosToInput(e.amount);
      _note.text = e.note;
      _billId = e.billId;
      _loanId = e.loanId;
      _incomeId = e.incomeId;
      _accountId = e.accountId;
      if (e.usdAmount != null) {
        _usd = true;
        _amount.text = centavosToInput(e.usdAmount!);
      }
      if (isValidDateKey(e.date)) _date = parseDateKey(e.date);
    } else if (widget.copyOf != null) {
      final c = widget.copyOf!;
      _type = c.type;
      _amount.text = centavosToInput(c.amount);
      _note.text = c.note;
      _billId = c.billId;
      _loanId = c.loanId;
      _incomeId = c.incomeId;
      _accountId = c.accountId;
      if (c.usdAmount != null) {
        _usd = true;
        _amount.text = centavosToInput(c.usdAmount!);
      }
    } else {
      _type = widget.initialType ?? EntryType.daily;
      _billId = widget.initialBillId;
      _loanId = widget.initialLoanId;
      final a = widget.initialAmount;
      if (a != null && a > 0) {
        _amount.text = centavosToInput(a);
        _autoAmountText = _amount.text;
      }
      final scan = widget.scan;
      if (scan != null) {
        _photoChange = PhotoChange.replace;
        _newPhotoPath = scan.photoPath;
        final g = scan.guess;
        if (g.amount != null && g.amount! > 0) {
          _amount.text = centavosToInput(g.amount!);
        }
        if (g.date != null) _date = g.date!;
        if (g.store != null) _note.text = g.store!;
      }
    }
  }

  /// New entries start from the account you used last for this type.
  void _useUsualAccount(AppState state) {
    final ids = <int>{for (final a in state.accounts) if (a.id != null) a.id!};
    final id = usualAccount(state.allEntries, _type, ids);
    _accountId = id;
    _accountAuto = id != null;
    // Amounts passed in (Pay, Scan) are pesos; the ₱ | \$ switch is there.
    _usd = false;
  }

  bool get _isNew => widget.existing == null && widget.copyOf == null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_categoryInit) {
      _categoryInit = true;
      final from = widget.existing ?? widget.copyOf;
      final saved = ExpenseCategory.fromDb(from?.category);
      if (saved != null) {
        _category = saved;
        _categoryAuto = false;
      } else {
        _category = AppScope.read(context).suggestCategory(_note.text);
      }
      _note.addListener(_followNote);
    }
    if (!_usualDone) {
      _usualDone = true;
      final state = AppScope.read(context);
      if (_isNew) _useUsualAccount(state);
      // A scan: the account the receipt names ("Paid: GCash") wins.
      final scan = widget.scan;
      if (scan != null) {
        final from = matchAccount(scan.guess.lines, state.accounts,
            transfer: scan.guess.transfer);
        if (from != null) {
          _accountId = from.id;
          _accountAuto = false;
          _accountFromReceipt = true;
        }
      }
    }
    // A loan payment with no loan chosen yet: pick the loan when there is
    // only one left to pay, and fill in what's due.
    if (widget.existing == null &&
        _type == EntryType.loanPayment &&
        _loanId == null) {
      _autoPickLoan(AppScope.read(context));
    }
  }

  bool get _amountIsAuto =>
      _amount.text.trim().isEmpty || _amount.text == _autoAmountText;

  void _fillAmount(int centavos) {
    if (centavos <= 0 || !_amountIsAuto) return;
    _amount.text = centavosToInput(centavos);
    _autoAmountText = _amount.text;
    _amountError = null;
  }

  /// What to pay on [loan] now: the amount due this month, else the whole
  /// balance.
  int _suggestedLoanAmount(AppState state, Loan loan) =>
      state.loanPaymentSuggestion(loan);

  List<Loan> _openLoans(AppState state) => <Loan>[
        for (final l in state.loans)
          if (l.id != null &&
              (state.loanBalanceOf(l) > 0 || l.id == _loanId))
            l,
      ];

  void _autoPickLoan(AppState state) {
    final open = _openLoans(state);
    if (open.length != 1) return;
    _loanId = open.single.id;
    _fillAmount(_suggestedLoanAmount(state, open.single));
  }

  void _onLoanChosen(AppState state, int? id) {
    setState(() {
      _loanId = id;
      _pickError = null;
      final loan = state.loanById(id);
      if (loan != null && _type == EntryType.loanPayment) {
        _fillAmount(_suggestedLoanAmount(state, loan));
      }
    });
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.removeListener(_followNote);
    _note.dispose();
    super.dispose();
  }

  bool get _isEditing => widget.existing != null;

  File? _previewFile(AppState state) {
    switch (_photoChange) {
      case PhotoChange.replace:
        final path = _newPhotoPath;
        return path == null ? null : File(path);
      case PhotoChange.remove:
        return null;
      case PhotoChange.keep:
        final e = widget.existing;
        return e == null ? null : state.photoFile(e);
    }
  }

  /// Picker key for "income that isn't one of the monthly ones".
  static const int _otherIncome = -1;

  void _onIncomeChosen(AppState state, int? id) {
    setState(() {
      _incomeId = id == null || id == _otherIncome ? null : id;
      final source = state.incomeById(_incomeId);
      if (source != null) _fillAmount(source.amount);
    });
  }

  void _onBillChosen(AppState state, int? id) {
    setState(() {
      _billId = id;
      _pickError = null;
      final bill = state.billById(id);
      if (bill != null) _fillAmount(bill.amount);
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() => _date = picked);
  }

  bool _accountIsUsd(AppState state) =>
      state.accountById(_accountId)?.usd ?? false;

  Future<void> _save() async {
    if (_saving) return;
    final typed = parseCentavos(_amount.text);
    final usd = _usd && _accountIsUsd(AppScope.read(context));
    final rate = PrefsScope.read(context).usdRate;
    final amount =
        typed == null ? null : (usd ? toPesoCentavos(typed, rate) : typed);
    final amountError =
        amount == null || amount <= 0 ? 'Enter an amount above ₱0' : null;
    String? pickError;
    if (_type == EntryType.bill && _billId == null) {
      pickError = 'Choose a bill';
    } else if (_type.needsLoan && _loanId == null) {
      pickError = 'Choose a loan';
    }
    setState(() {
      _amountError = amountError;
      _pickError = pickError;
    });
    if (amount == null || amountError != null || pickError != null) return;

    final state = AppScope.read(context);
    final existing = widget.existing;
    final entry = Entry(
      id: existing?.id,
      type: _type,
      amount: amount,
      note: _note.text,
      date: dateKey(_date),
      billId: _billId,
      loanId: _loanId,
      incomeId: _incomeId,
      photo: existing?.photo,
      createdAt: existing?.createdAt ?? DateTime.now().toIso8601String(),
      accountId: _accountId,
      usdAmount: usd ? typed : null,
      debtId: existing?.debtId,
      category: _isSpend ? _category?.dbValue : existing?.category,
    );
    // You changed the category: remember it for this store or note.
    if (_isSpend && !_categoryAuto && _category != null &&
        _note.text.trim().isNotEmpty) {
      await state.rememberCategory(_note.text, _category!);
    }

    setState(() => _saving = true);
    try {
      await state.saveEntry(
        entry,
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
    HapticFeedback.lightImpact();
    showSavePulse(context);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing
            ? 'Edit entry'
            : widget.scan != null
                ? 'Check and save'
                : _type == EntryType.loanPayment
                ? 'Pay a loan'
                : 'Add entry'),
      ),
      // v1.27: big amount on top, keycap pad and Save at the bottom. The
      // pad hides while the phone keyboard is up (typing a note).
      body: SafeArea(top: false, child: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          if (widget.scan != null) ...<Widget>[
            _ScanNote(guess: widget.scan!.guess, match: widget.scan!.match),
            const SizedBox(height: 16),
          ],
          _amountDisplay(state),
          ..._againChips(state),
          ..._usdLine(state),
          const SizedBox(height: 16),
          TypeSelector(
            value: _type,
            onChanged: (t) => setState(() {
              _type = t;
              _pickError = null;
              if (_isNew && (_accountAuto || _accountId == null)) {
                _useUsualAccount(state);
              }
              if (t == EntryType.loanPayment && _loanId == null) {
                _autoPickLoan(state);
              } else if (t == EntryType.loanPayment) {
                final loan = state.loanById(_loanId);
                if (loan != null) {
                  _fillAmount(_suggestedLoanAmount(state, loan));
                }
              } else if (t == EntryType.bill) {
                final bill = state.billById(_billId);
                if (bill != null) _fillAmount(bill.amount);
              } else if (t == EntryType.income) {
                final source = state.incomeById(_incomeId);
                if (source != null) _fillAmount(source.amount);
              }
            }),
          ),
          ..._linkedPicker(state),
          ..._accountPicker(state),
          const SizedBox(height: 16),
          PhotoSection(
            file: _previewFile(state),
            addLabel: _type == EntryType.loanPayment
                ? 'Add photo of payment'
                : 'Add receipt photo',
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
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Note (optional)',
              border: OutlineInputBorder(),
            ),
          ),
          if (_isSpend) ...<Widget>[
            const SizedBox(height: 14),
            CategoryPicker(
              value: _category,
              pickedFrom: _categoryAuto && _note.text.trim().isNotEmpty
                  ? _note.text.trim()
                  : null,
              onChanged: (c) => setState(() {
                _category = c;
                _categoryAuto = false;
              }),
            ),
          ],
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_outlined),
            title: Text(dayLabel(_date)),
            subtitle: const Text('Date'),
            onTap: _pickDate,
          ),
        ],
            ),
          ),
          if (MediaQuery.viewInsetsOf(context).bottom == 0)
            KeycapPad(
              controller: _amount,
              onChanged: () => setState(() => _amountError = null),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SizedBox(
              width: double.infinity,
              height: 56,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.check_rounded),
                label: Text(
                  _saveLabel(state),
                  style: const TextStyle(
                    fontFamily: displayFont,
                    fontFamilyFallback: fontFallback,
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                  ),
                ),
              ),
            ),
          ),
        ],
      )),
    );
  }

  String get _currency => _usd && _accountIsUsd(AppScope.read(context)) ? '\$' : '₱';

  /// "Save ₱2,895" once a valid amount is typed, else "Save".
  String _saveLabel(AppState state) {
    final v = parseCentavos(_amount.text);
    if (v == null || v == 0) return 'Save';
    return _currency == '₱' ? 'Save ${formatPeso(v)}' : 'Save \$${centavosToInput(v)}';
  }

  /// The amount as typed, big; "= ₱605" under a sum; what Safe to spend
  /// becomes after a daily or one-time spend; and any error.
  Widget _amountDisplay(AppState state) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final raw = _amount.text.replaceAll('-', '−').replaceAll('*', '×');
    final value = parseCentavos(_amount.text);
    final isSum = isAmountExpression(_amount.text);
    final empty = raw.isEmpty;
    final lines = <Widget>[];
    if (isSum && value != null) {
      lines.add(Text(
        '= ${_currency == '₱' ? formatPeso(value) : '\$${centavosToInput(value)}'}',
        style: theme.textTheme.titleMedium?.copyWith(
          color: scheme.onSurfaceVariant,
          fontFeatures: tabularFigures,
        ),
      ));
    }
    final spending =
        _type == EntryType.daily || _type == EntryType.oneTime;
    final isToday = DateUtils.isSameDay(_date, DateTime.now());
    if (spending && !_isEditing && isToday && _currency == '₱' &&
        value != null && value > 0) {
      final s = state.safeToSpendNow;
      final after = safeAfterSpending(s, value);
      final good = after.short == 0 && after.perDay > 0;
      lines.add(Text.rich(
        TextSpan(children: <InlineSpan>[
          const TextSpan(text: 'Safe to spend after this: '),
          TextSpan(
            text: after.short > 0
                ? '${formatPeso(after.short ~/ 100 * 100)} short'
                : '${formatPeso(after.perDay ~/ 100 * 100)} a day',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: after.short > 0
                  ? debtColor(context)
                  : good && after.perDay >= s.perDay ~/ 2
                      ? incomeColor(context)
                      : billsColor(context),
            ),
          ),
        ]),
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyMedium
            ?.copyWith(color: scheme.onSurfaceVariant),
      ));
    }
    if (_amountError != null) {
      lines.add(Text(
        _amountError!,
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
      ));
    }
    return Semantics(
      label: 'Amount',
      value: empty ? 'empty' : '$_currency$raw',
      child: Column(
        children: <Widget>[
          Text(
            'How much?',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '$_currency${empty ? '0' : raw}',
              maxLines: 1,
              style: theme.textTheme.displayMedium?.copyWith(
                fontWeight: FontWeight.w800,
                fontFeatures: tabularFigures,
                color: empty ? scheme.outline : scheme.onSurface,
              ),
            ),
          ),
          for (final l in lines) ...<Widget>[const SizedBox(height: 4), l],
        ],
      ),
    );
  }

  /// "Again?": your three newest spends with a note, one tap to fill the
  /// amount, note, type and account. Only on a new daily or one-time spend.
  List<Widget> _againChips(AppState state) {
    if (!_isNew ||
        widget.scan != null ||
        widget.initialAmount != null ||
        widget.initialType != null ||
        (_type != EntryType.daily && _type != EntryType.oneTime)) {
      return const <Widget>[];
    }
    final recent = recentSpends(state.allEntries);
    if (recent.isEmpty) return const <Widget>[];
    final theme = Theme.of(context);
    final ids = <int>{for (final a in state.accounts) if (a.id != null) a.id!};
    return <Widget>[
      const SizedBox(height: 14),
      Text(
        'AGAIN?',
        style: theme.textTheme.labelSmall?.copyWith(
          letterSpacing: 1.1,
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: <Widget>[
          for (final r in recent)
            ChoiceChip(
              showCheckmark: false,
              // A long name is cut, never the amount.
              label: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Flexible(
                    child: Text(r.note,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                  const SizedBox(width: 6),
                  Text(formatPeso(r.amount)),
                ],
              ),
              selected: _againNote == r.note,
              onSelected: (_) {
                HapticFeedback.selectionClick();
                setState(() {
                  _againNote = r.note;
                  _type = r.type;
                  _amount.text = centavosToInput(r.amount);
                  _autoAmountText = null;
                  _note.text = r.note;
                  _amountError = null;
                  final id = r.accountId;
                  _accountId = id != null && ids.contains(id) ? id : null;
                  _accountAuto = false;
                  _usd = false;
                });
              },
            ),
        ],
      ),
    ];
  }

  /// "₱ | \$" switch and "= ₱32,000.00 at ₱64.00 per \$1" for a dollar
  /// account.
  List<Widget> _usdLine(AppState state) {
    if (!_accountIsUsd(state)) return const <Widget>[];
    final rate = PrefsScope.of(context).usdRate;
    final typed = parseCentavos(_amount.text);
    return <Widget>[
      const SizedBox(height: 8),
      Row(
        children: <Widget>[
          SegmentedButton<bool>(
            segments: const <ButtonSegment<bool>>[
              ButtonSegment<bool>(value: false, label: Text('₱')),
              ButtonSegment<bool>(value: true, label: Text('\$')),
            ],
            selected: <bool>{_usd},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => _usd = v.first),
          ),
          const SizedBox(width: 12),
          if (_usd && typed != null)
            Expanded(
              child: Text(
                '= ${formatPeso(toPesoCentavos(typed, rate))} at '
                '${formatPeso(rate)} per \$1',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
        ],
      ),
    ];
  }

  /// Which account: "Into" for money coming in, "From" for money going out.
  /// Cash is picked unless you change it. Hidden until you add an account.
  List<Widget> _accountPicker(AppState state) {
    final accounts = state.accounts;
    if (accounts.isEmpty) return const <Widget>[];
    final into = _type.isMoneyIn;
    Widget chip(int? id, String name) => ChoiceChip(
          label: Text(name),
          selected: _accountId == id,
          onSelected: (_) => setState(() {
            _accountId = id;
            _accountAuto = false;
            _accountFromReceipt = false;
            final usd = state.accountById(id)?.usd ?? false;
            if (!usd) _usd = false;
            if (usd && widget.existing == null) _usd = true;
          }),
        );
    return <Widget>[
      const SizedBox(height: 16),
      Text(
          '${into ? 'Into' : 'From'}'
          '${_accountFromReceipt ? ' · from the receipt' : _accountAuto && _accountId != null ? ' · your usual for ${_type.label}' : ''}',
          style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: <Widget>[
          chip(null, 'Cash'),
          for (final a in accounts)
            if (a.id != null) chip(a.id, a.name),
        ],
      ),
    ];
  }

  List<Widget> _linkedPicker(AppState state) {
    switch (_type) {
      case EntryType.bill:
        final billChoices = <int, String>{
          for (final b in state.bills)
            if (b.id != null && (b.active || b.id == _billId)) b.id!: b.name,
        };
        return <Widget>[
          const SizedBox(height: 16),
          if (billChoices.isEmpty)
            const Text('No bills yet. Add one on the Monthly tab.')
          else
            PickerField(
              label: 'Bill',
              hint: 'Choose a bill',
              value: _billId,
              choices: billChoices,
              errorText: _pickError,
              onChanged: (id) => _onBillChosen(state, id),
            ),
        ];
      case EntryType.adjustIn:
      case EntryType.adjustOut:
        return <Widget>[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: <Widget>[
              ChoiceChip(
                avatar: const Icon(Icons.add, size: 18),
                label: const Text('Add to cash'),
                selected: _type == EntryType.adjustIn,
                onSelected: (_) =>
                    setState(() => _type = EntryType.adjustIn),
              ),
              ChoiceChip(
                avatar: const Icon(Icons.remove, size: 18),
                label: const Text('Take from cash'),
                selected: _type == EntryType.adjustOut,
                onSelected: (_) =>
                    setState(() => _type = EntryType.adjustOut),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Fixes your cash without counting as income or spending.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ];
      case EntryType.loanPayment:
      case EntryType.loanReceived:
        final paying = _type == EntryType.loanPayment;
        final loanChoices = <int, String>{
          for (final l in paying ? _openLoans(state) : state.loans)
            if (l.id != null) l.id!: l.name,
        };
        final chosen = state.loanById(_loanId);
        return <Widget>[
          const SizedBox(height: 16),
          if (loanChoices.isEmpty)
            Text(paying && state.loans.isNotEmpty
                ? 'All loans are paid off.'
                : 'No loans yet. Add one on the Owed tab.')
          else
            PickerField(
              label: 'Loan',
              hint: 'Choose a loan',
              value: _loanId,
              choices: loanChoices,
              errorText: _pickError,
              onChanged: (id) => _onLoanChosen(state, id),
            ),
          if (paying && chosen != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              _loanHint(state, chosen),
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ];
      case EntryType.income:
        final incomeChoices = <int, String>{
          _otherIncome: 'Other income (not monthly)',
          for (final i in state.incomes)
            if (i.id != null && (i.active || i.id == _incomeId))
              i.id!: '${i.name} · every ${ordinalDay(i.day)}',
        };
        if (incomeChoices.length == 1) return const <Widget>[];
        return <Widget>[
          const SizedBox(height: 16),
          PickerField(
            label: 'Monthly income',
            hint: 'Other income (not monthly)',
            value: _incomeId ?? _otherIncome,
            choices: incomeChoices,
            onChanged: (id) => _onIncomeChosen(state, id),
          ),
        ];
      case EntryType.oneTime:
      case EntryType.daily:
      case EntryType.transfer:
      case EntryType.savingsTake:
      case EntryType.savingsBack:
      case EntryType.lent:
      case EntryType.collected:
      case EntryType.borrowed:
      case EntryType.repaid:
        return const <Widget>[];
    }
  }

  /// "Due this month ₱5,000 · Balance ₱20,000"
  String _loanHint(AppState state, Loan loan) {
    final due = state.loanDueOf(loan);
    final balance = state.loanBalanceOf(loan);
    if (balance <= 0) return 'Paid off';
    final dueText = due > 0
        ? 'Due this month ${formatPeso(due)}'
        : 'Next payment ${formatPeso(state.loanPaymentSuggestion(loan))}';
    return '$dueText · Balance ${formatPeso(balance)}';
  }
}


/// A receipt photo and what was read from it.
class ScannedReceipt {
  const ScannedReceipt({
    required this.photoPath,
    required this.guess,
    this.match,
  });

  final String photoPath;
  final ReceiptGuess guess;

  /// The loan or bill this receipt pays, when it was recognised.
  final PaymentMatch? match;
}

/// Top of "Check and save": says what was filled in from the receipt, or
/// why nothing was.
class _ScanNote extends StatelessWidget {
  const _ScanNote({required this.guess, this.match});

  final ReceiptGuess guess;
  final PaymentMatch? match;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final read = <String>[
      if (guess.amount != null) 'the total',
      if (guess.date != null) 'the date',
      if (guess.store != null) 'the store',
    ];
    final String message;
    final bool problem;
    if (guess.error != null) {
      problem = true;
      message = 'The phone couldn’t read this photo, so type the amount. '
          'The photo is still attached.\n\nWhat went wrong: ${guess.error}';
    } else if (guess.noText) {
      problem = true;
      message = 'No text was found in this photo. Type the amount; the '
          'photo is attached.';
    } else if (read.isEmpty) {
      problem = true;
      message = 'Read the text but couldn’t find a total, date or store. '
          'Type the amount; the photo is attached.';
    } else {
      problem = false;
      final what = read.length == 1
          ? read.single
          : '${read.sublist(0, read.length - 1).join(', ')} and ${read.last}';
      message = 'Filled in $what from your receipt. Check them before you '
          'save.${guess.amount == null ? ' Couldn’t find the total, so '
              'type it in.' : ''}';
    }
    final m = match;
    final matchLine = m == null
        ? ''
        : '\n\nThis looks like a payment for ${m.candidate.name}, so it’s '
            'set as ${m.label}. Change the type below if it isn’t.';
    final bg = problem
        ? theme.colorScheme.errorContainer
        : theme.colorScheme.primaryContainer;
    final fg = problem
        ? theme.colorScheme.onErrorContainer
        : theme.colorScheme.onPrimaryContainer;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(
                problem
                    ? Icons.error_outline
                    : Icons.document_scanner_outlined,
                color: fg,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  problem ? message : '$message$matchLine',
                  style: theme.textTheme.bodyMedium?.copyWith(color: fg),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
