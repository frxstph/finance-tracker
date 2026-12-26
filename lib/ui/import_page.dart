import 'dart:io';

import 'package:flutter/material.dart';

import '../data/receipt_reader.dart';
import '../domain/bulk_import.dart';
import '../domain/dates.dart';
import '../domain/money.dart';
import '../domain/models.dart';
import '../domain/calc.dart';
import '../domain/categories.dart';
import '../domain/receipt_match.dart';
import '../domain/receipt_parser.dart';
import '../domain/receipt_transfer.dart';
import '../domain/recent.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'widgets/amount_field.dart';
import 'widgets/dialogs.dart';
import 'privacy.dart';
import 'widgets/category_picker.dart';

/// "Choose photos" with several picked: reads each photo on the phone,
/// then "Check before adding" lists them with what was found and what needs
/// a look. Nothing is saved until "Add N entries"; then a summary with Undo
/// all. Design: the "Add several receipts" canvas.
class ImportPage extends StatefulWidget {
  const ImportPage({super.key, required this.photoPaths, this.guesses});

  final List<String> photoPaths;

  /// Already read (a single scan of a transfer): skips reading again.
  final List<ReceiptGuess>? guesses;

  @override
  State<ImportPage> createState() => _ImportPageState();
}

enum _Filter { all, attention, ready }

class _ImportPageState extends State<ImportPage> {
  final List<ImportDraft> _drafts = <ImportDraft>[];
  List<ImportReview> _reviews = const <ImportReview>[];
  bool _reading = true;
  bool _stop = false;
  bool _adding = false;
  _Filter _filter = _Filter.all;
  EntryType _typeForAll = EntryType.daily;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _readAll());
  }

  Future<void> _readAll() async {
    for (var n = 0; n < widget.photoPaths.length; n++) {
      if (_stop || !mounted) break;
      final path = widget.photoPaths[n];
      final given = widget.guesses;
      final guess = given != null && n < given.length
          ? given[n]
          : await ReceiptReader.read(path);
      if (!mounted) return;
      final state = AppScope.read(context);
      final match = matchPayment(guess, state.paymentCandidates);
      // From: the account the receipt names, else the usual one.
      final from =
          matchAccount(guess.lines, state.accounts, transfer: guess.transfer);
      final ids = <int>{
        for (final a in state.accounts)
          if (a.id != null) a.id!,
      };
      setState(() => _drafts.add(ImportDraft(
            photoPath: path,
            guess: guess,
            match: match,
            accountId: from?.id ??
                usualAccount(state.allEntries, match?.type ?? EntryType.daily,
                    ids),
            accountHint: from?.hint,
            toAccountId: matchToAccount(guess.transfer, state.accounts),
          )..category = state.suggestCategory(guess.store ?? '')));
    }
    if (!mounted) return;
    _review(setDefaults: true);
    setState(() => _reading = false);
    // One photo that needs a look: straight to Check and save.
    if (_drafts.length == 1 && _reviews.first.status != ImportStatus.ready) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fix(0);
      });
    }
  }

  /// Works out each draft's status. On the first pass (and after a fix) it
  /// also ticks the ones that can go in.
  void _review({bool setDefaults = false, int? fixedIndex}) {
    final state = AppScope.read(context);
    _reviews = reviewDrafts(_drafts, state.allEntries, DateTime.now());
    for (var i = 0; i < _drafts.length; i++) {
      if (setDefaults || i == fixedIndex) {
        _drafts[i].include = _reviews[i].addByDefault;
      } else if (!_reviews[i].addByDefault &&
          _reviews[i].status == ImportStatus.needsFix) {
        _drafts[i].include = false;
      }
    }
  }

  bool _needsAttention(int i) => _reviews[i].status != ImportStatus.ready;

  List<int> get _visible => <int>[
        for (var i = 0; i < _drafts.length; i++)
          if (_filter == _Filter.all ||
              (_filter == _Filter.attention && _needsAttention(i)) ||
              (_filter == _Filter.ready && !_needsAttention(i)))
            i,
      ];

  List<int> get _included => <int>[
        for (var i = 0; i < _drafts.length; i++)
          if (_drafts[i].include && _reviews[i].status != ImportStatus.needsFix)
            i,
      ];

  int _count(ImportStatus s) => _reviews.where((r) => r.status == s).length;

  Future<void> _fix(int index) async {
    var i = index;
    while (mounted) {
      final result = await showModalBottomSheet<_FixResult>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        builder: (_) => _FixSheet(
          draft: _drafts[i],
          review: _reviews[i],
          position: i + 1,
          total: _drafts.length,
        ),
      );
      if (!mounted || result == null) return;
      setState(() {
        if (result == _FixResult.leaveOut) {
          _drafts[i].include = false;
          _review();
        } else {
          _drafts[i].fixed = true;
          _review(fixedIndex: i);
          _drafts[i].include = _reviews[i].status != ImportStatus.needsFix;
        }
      });
      if (result != _FixResult.saveAndNext) return;
      // Next photo that still needs attention, after this one.
      int? next;
      for (var j = 1; j <= _drafts.length; j++) {
        final k = (i + j) % _drafts.length;
        if (k != i &&
            (_reviews[k].status == ImportStatus.needsFix ||
                _reviews[k].status == ImportStatus.check) &&
            !_drafts[k].fixed) {
          next = k;
          break;
        }
      }
      if (next == null) return;
      i = next;
    }
  }

  Future<void> _add() async {
    final state = AppScope.read(context);
    final picked = _included;
    if (picked.isEmpty) return;
    setState(() => _adding = true);
    final cashBefore = state.cashNow;
    final safeBefore = _safeText(state.safeToSpendNow);
    final now = DateTime.now().toIso8601String();
    final plain = <int>[
      for (final i in picked)
        if (_drafts[i].isPlainEntry) i,
    ];
    final ids = <int>[];
    final debtIds = <int>[];
    try {
      ids.addAll(await state.addEntries(
        <Entry>[
          for (final i in plain)
            Entry(
              type: _drafts[i].entryType,
              amount: _drafts[i].amount!,
              note: _drafts[i].note,
              date: dateKey(_drafts[i].date!),
              loanId: _drafts[i].loanId,
              billId: _drafts[i].billId,
              accountId: _drafts[i].accountId,
              category: _drafts[i].entryType == EntryType.daily ||
                      _drafts[i].entryType == EntryType.oneTime
                  ? _drafts[i].category?.dbValue
                  : null,
              createdAt: now,
            ),
        ],
        <String?>[for (final i in plain) _drafts[i].photoPath],
      ));
      for (final i in picked) {
        final d = _drafts[i];
        final day = dateKey(d.date!);
        switch (d.kind) {
          case TransferKind.lent:
            debtIds.add(await state.addDebt(
              Debt(
                name: d.person,
                kind: DebtKind.lent,
                amount: d.amount!,
                created: day,
                dueDate: d.dueDate,
                note: d.note == d.person ? '' : d.note,
              ),
              accountId: d.accountId,
              photoPath: d.photoPath,
            ));
          case TransferKind.paidBack:
            final debt = state.debtById(d.debtId);
            if (debt != null) {
              final id = await state.payDebt(debt,
                  amount: d.amount!,
                  accountId: d.accountId,
                  date: day,
                  photoPath: d.photoPath);
              if (id != null) ids.add(id);
            }
          case TransferKind.own:
            ids.add(await state.transferMoney(
              from: d.accountId,
              to: d.toAccountId,
              amount: d.amount!,
              note: d.note,
              date: day,
              photoPath: d.photoPath,
            ));
          case TransferKind.spend:
          case null:
            break;
        }
      }
      for (final i in plain) {
        final d = _drafts[i];
        if (!d.categoryAuto && d.category != null && d.note.trim().isNotEmpty) {
          await state.rememberCategory(d.note, d.category!);
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _adding = false);
      showMessage(context, 'Could not add: $e');
      return;
    }
    if (!mounted) return;
    final entries = <Entry>[
      for (final id in ids)
        if (state.entryById(id) != null) state.entryById(id)!,
      for (final e in state.allEntries)
        if (e.debtId != null && debtIds.contains(e.debtId) &&
            e.type == EntryType.lent)
          e,
    ];
    final dates = <DateTime>[for (final i in picked) _drafts[i].date!]..sort();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => _SummaryPage(
          ids: ids,
          debtIds: debtIds,
          entries: entries,
          leftOut: _drafts.length - picked.length,
          duplicates: <int>[
            for (var i = 0; i < _drafts.length; i++)
              if (!picked.contains(i) &&
                  _reviews[i].status == ImportStatus.duplicate)
                i,
          ].length,
          first: dates.first,
          last: dates.last,
          cashBefore: cashBefore,
          safeBefore: safeBefore,
        ),
      ),
    );
  }

  Future<bool> _confirmClose() async {
    if (_drafts.isEmpty) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Close without adding?'),
        content: const Text('Nothing from these photos has been saved yet.'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep checking'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_reading) {
          setState(() => _stop = true);
          return;
        }
        if (await _confirmClose() && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: _reading ? _buildReading(context) : _buildReview(context),
    );
  }

  Widget _buildReading(BuildContext context) {
    final theme = Theme.of(context);
    final total = widget.photoPaths.length;
    final done = _drafts.length;
    final problems = _drafts
        .where((d) => d.amount == null || d.date == null)
        .length;
    return Scaffold(
      appBar: AppBar(title: Text('Reading ${done + 1 > total ? total : done + 1} of $total')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
        children: <Widget>[
          LinearProgressIndicator(
            value: total == 0 ? null : done / total,
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
          ),
          const SizedBox(height: 10),
          Text(
            'Reading happens on your phone. Nothing is saved until you check '
            'and accept.',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 0.78,
            children: <Widget>[
              for (var i = 0; i < total; i++)
                _Thumb(
                  path: widget.photoPaths[i],
                  state: i < done
                      ? _ThumbState.done
                      : i == done
                          ? _ThumbState.reading
                          : _ThumbState.waiting,
                ),
            ],
          ),
          const SizedBox(height: 20),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                'So far: ${done - problems} read fine · $problems need a fix',
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
            onPressed: _stop ? null : () => setState(() => _stop = true),
            child: Text(_stop ? 'Stopping…' : 'Stop and review what’s read'),
          ),
        ),
      ),
    );
  }

  Widget _buildReview(BuildContext context) {
    final theme = Theme.of(context);
    if (_drafts.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Check before adding')),
        body: const Center(child: Text('No photos were read.')),
      );
    }
    final included = _included;
    final readyTotal = included.fold<int>(
        0, (sum, i) => sum + (_drafts[i].amount ?? 0));
    final dates = <DateTime>[
      for (final d in _drafts)
        if (d.date != null) d.date!,
    ]..sort();
    final range = dates.isEmpty
        ? ''
        : ' · ${_shortRange(dates.first, dates.last)}';
    final attention = _reviews.where((r) => r.status != ImportStatus.ready).length;
    final skipped = widget.photoPaths.length - _drafts.length;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close),
          onPressed: () async {
            if (await _confirmClose() && context.mounted) {
              Navigator.of(context).pop();
            }
          },
        ),
        title: const Text('Check before adding'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: <Widget>[
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '${_drafts.length} photos read$range'
                    '${skipped > 0 ? ' · $skipped not read' : ''}',
                    style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 4),
                  Text.rich(
                    TextSpan(children: <InlineSpan>[
                      TextSpan(
                        text: formatPeso(-readyTotal),
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: debtColor(context),
                        ),
                      ),
                      TextSpan(
                        text: '  ticked to add',
                        style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      _StatusPill(
                          status: ImportStatus.ready,
                          text: '${_count(ImportStatus.ready)} ready'),
                      if (_count(ImportStatus.check) > 0)
                        _StatusPill(
                            status: ImportStatus.check,
                            text: '${_count(ImportStatus.check)} to check'),
                      if (_count(ImportStatus.needsFix) > 0)
                        _StatusPill(
                            status: ImportStatus.needsFix,
                            text: '${_count(ImportStatus.needsFix)} need a fix'),
                      if (_count(ImportStatus.duplicate) > 0)
                        _StatusPill(
                            status: ImportStatus.duplicate,
                            text:
                                '${_count(ImportStatus.duplicate)} possible duplicate'),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            children: <Widget>[
              ChoiceChip(
                label: Text('All ${_drafts.length}'),
                selected: _filter == _Filter.all,
                onSelected: (_) => setState(() => _filter = _Filter.all),
              ),
              ChoiceChip(
                label: Text('Needs attention $attention'),
                selected: _filter == _Filter.attention,
                onSelected: (_) => setState(() => _filter = _Filter.attention),
              ),
              ChoiceChip(
                label: Text('Ready ${_drafts.length - attention}'),
                selected: _filter == _Filter.ready,
                onSelected: (_) => setState(() => _filter = _Filter.ready),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final i in _visible)
            _DraftRow(
              draft: _drafts[i],
              review: _reviews[i],
              onToggle: _reviews[i].status == ImportStatus.needsFix
                  ? () => _fix(i)
                  : () => setState(
                      () => _drafts[i].include = !_drafts[i].include),
              onOpen: () => _fix(i),
            ),
          if (_visible.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text('Nothing here.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          decoration: BoxDecoration(
            border: Border(
                top: BorderSide(color: theme.colorScheme.outlineVariant)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text('Ticked ones go in as',
                        style: theme.textTheme.bodyMedium),
                  ),
                  DropdownButton<EntryType>(
                    value: _typeForAll,
                    onChanged: (t) {
                      if (t == null) return;
                      setState(() {
                        _typeForAll = t;
                        // Receipts recognised as a loan or bill payment
                        // keep that type.
                        for (final d in _drafts) {
                          if (d.match == null) d.type = t;
                        }
                      });
                    },
                    items: const <DropdownMenuItem<EntryType>>[
                      DropdownMenuItem<EntryType>(
                          value: EntryType.daily, child: Text('Daily')),
                      DropdownMenuItem<EntryType>(
                          value: EntryType.oneTime, child: Text('One-time')),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 4),
              FilledButton(
                style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52)),
                onPressed: included.isEmpty || _adding ? null : _add,
                child: Text(_adding
                    ? 'Adding…'
                    : included.isEmpty
                        ? 'Tick photos to add'
                        : 'Add ${included.length} '
                            '${included.length == 1 ? 'entry' : 'entries'}'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _shortRange(DateTime a, DateTime b) {
  final left = shortDayLabel(a).substring(4);
  final right = shortDayLabel(b).substring(4);
  if (left == right) return left;
  if (a.month == b.month && a.year == b.year) {
    return '${a.day}–$right';
  }
  return '$left – $right';
}

enum _ThumbState { done, reading, waiting }

class _Thumb extends StatelessWidget {
  const _Thumb({required this.path, required this.state});

  final String path;
  final _ThumbState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        Positioned.fill(
          child: Opacity(
            opacity: state == _ThumbState.waiting ? 0.45 : 1,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: state == _ThumbState.reading
                    ? Border.all(color: scheme.primary, width: 3)
                    : null,
              ),
              clipBehavior: Clip.antiAlias,
              child: Image.file(File(path), fit: BoxFit.cover, cacheWidth: 200),
            ),
          ),
        ),
        if (state == _ThumbState.done)
          Positioned(
            right: -6,
            top: -6,
            child: CircleAvatar(
              radius: 11,
              backgroundColor: scheme.primary,
              child: Icon(Icons.check, size: 15, color: scheme.onPrimary),
            ),
          ),
      ],
    );
  }
}

/// Colours per status: green ready, amber check, orange needs a fix,
/// purple possible duplicate.
(Color, Color) _statusColors(ImportStatus s, Brightness b) {
  final dark = b == Brightness.dark;
  switch (s) {
    case ImportStatus.ready:
      return dark
          ? (const Color(0xFF1E3A2A), const Color(0xFFBFEBD0))
          : (const Color(0xFFDDF1E5), const Color(0xFF14532D));
    case ImportStatus.check:
      return dark
          ? (const Color(0xFF3D3214), const Color(0xFFF5DE9A))
          : (const Color(0xFFFFF1C7), const Color(0xFF6B4A00));
    case ImportStatus.needsFix:
      return dark
          ? (const Color(0xFF452714), const Color(0xFFF8C9A6))
          : (const Color(0xFFFBE1CC), const Color(0xFF7A3300));
    case ImportStatus.duplicate:
      return dark
          ? (const Color(0xFF2E2745), const Color(0xFFD5CBF2))
          : (const Color(0xFFE7E2F3), const Color(0xFF4A3A7A));
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status, required this.text});

  final ImportStatus status;
  final String text;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = _statusColors(status, Theme.of(context).brightness);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: Theme.of(context)
            .textTheme
            .labelMedium
            ?.copyWith(color: fg, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _DraftRow extends StatelessWidget {
  const _DraftRow({
    required this.draft,
    required this.review,
    required this.onToggle,
    required this.onOpen,
  });

  final ImportDraft draft;
  final ImportReview review;
  final VoidCallback onToggle;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final amount = draft.amount;
    final date = draft.date;
    final title = draft.note.trim().isEmpty ? 'Receipt' : draft.note.trim();
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 12, 8),
          child: Row(
            children: <Widget>[
              Checkbox(
                value: draft.include &&
                    review.status != ImportStatus.needsFix,
                onChanged: (_) => onToggle(),
              ),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.file(
                  File(draft.photoPath),
                  width: 44,
                  height: 56,
                  fit: BoxFit.cover,
                  cacheWidth: 132,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          amount == null ? 'Add amount' : formatPeso(-amount),
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: amount == null ? null : debtColor(context),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      date == null
                          ? 'No date found · tap to add'
                          : '${shortDayLabel(date)} · ${draft.typeLabel}',
                      style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 4),
                    _StatusPill(status: review.status, text: review.reason),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _FixResult { save, saveAndNext, leaveOut }

/// Something you still owe, to pick under "Who did you pay back?".
typedef _OwedItem = ({int? loanId, int? debtId, String name, int left});

/// One photo (tap to see it big) with its amount, date, account, type and
/// note to fix. A transfer to a person also asks what it was.
class _FixSheet extends StatefulWidget {
  const _FixSheet({
    required this.draft,
    required this.review,
    required this.position,
    required this.total,
  });

  final ImportDraft draft;
  final ImportReview review;
  final int position;
  final int total;

  @override
  State<_FixSheet> createState() => _FixSheetState();
}

class _FixSheetState extends State<_FixSheet> {
  late final TextEditingController _amount = TextEditingController(
    text: widget.draft.amount == null
        ? ''
        : centavosToInput(widget.draft.amount!),
  );
  late final TextEditingController _note =
      TextEditingController(text: widget.draft.note);
  late DateTime? _date = widget.draft.date;
  late EntryType _type = widget.draft.type;
  late int? _accountId = widget.draft.accountId;
  late String? _accountHint = widget.draft.accountHint;
  late TransferKind? _kind = widget.draft.kind;
  late int? _debtId = widget.draft.debtId;
  late int? _paidLoanId = widget.draft.paidLoanId;
  late int? _toAccountId = widget.draft.toAccountId;
  late String? _dueDate = widget.draft.dueDate;
  late ExpenseCategory? _category = widget.draft.category;
  late bool _categoryAuto = widget.draft.categoryAuto;
  String? _amountError;

  ImportDraft get _d => widget.draft;
  String get _first => _d.person.split(' ').first;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: DateTime(now.year - 2),
      lastDate: now,
      helpText: 'Date on the receipt',
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _pickDue() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now.add(const Duration(days: 7)),
      firstDate: now,
      lastDate: DateTime(now.year + 3),
      helpText: 'Pay back by',
    );
    if (picked != null) setState(() => _dueDate = dateKey(picked));
  }

  void _showPhoto() {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: InteractiveViewer(
                maxScale: 6,
                child: Image.file(File(_d.photoPath), fit: BoxFit.contain),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: SafeArea(
                child: IconButton.filledTonal(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.close),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _pickKind(TransferKind k, AppState state) {
    setState(() {
      _kind = k;
      if (k == TransferKind.spend && _type == EntryType.loanPayment) {
        // Their name matched a loan, but this wasn't paying it back.
        _type = EntryType.oneTime;
      }
      if (k == TransferKind.paidBack && _debtId == null && _paidLoanId == null) {
        // The loan with this person's name, if there's one.
        final theirs = _owedItems(state).where((o) => samePerson(o.name, _d.person));
        if (theirs.isNotEmpty) {
          _paidLoanId = theirs.first.loanId;
          _debtId = theirs.first.debtId;
        }
      }
    });
  }

  /// What you still owe: open loans, then older I owe items. This person's
  /// come first.
  List<_OwedItem> _owedItems(AppState state) {
    final all = <_OwedItem>[
      for (final l in state.loans)
        if (state.loanBalanceOf(l) > 0)
          (loanId: l.id, debtId: null, name: l.name, left: state.loanBalanceOf(l)),
      for (final d in state.openDebts(toMe: false))
        (loanId: null, debtId: d.id, name: d.name, left: state.debtLeftOf(d)),
    ];
    return <_OwedItem>[
      for (final o in all)
        if (samePerson(o.name, _d.person)) o,
      for (final o in all)
        if (!samePerson(o.name, _d.person)) o,
    ];
  }

  bool _isPicked(_OwedItem o) => o.loanId != null
      ? o.loanId == _paidLoanId
      : o.debtId != null && o.debtId == _debtId;

  void _done(_FixResult result) {
    if (result == _FixResult.leaveOut) {
      Navigator.of(context).pop(result);
      return;
    }
    final amount = parseCentavos(_amount.text);
    if (amount == null || amount <= 0) {
      setState(() => _amountError = 'Enter the amount on the receipt');
      return;
    }
    if (_date == null) {
      _pickDate();
      return;
    }
    final d = widget.draft;
    if (d.amount != amount || d.date != _date) d.fixed = true;
    d
      ..amount = amount
      ..date = _date
      ..type = _type
      ..note = _note.text.trim()
      ..accountId = _accountId
      ..accountHint = _accountHint
      ..kind = _kind
      ..debtId = _kind == TransferKind.paidBack ? _debtId : null
      ..paidLoanId = _kind == TransferKind.paidBack ? _paidLoanId : null
      ..toAccountId = _toAccountId
      ..dueDate = _kind == TransferKind.lent ? _dueDate : null
      ..category = _category
      ..categoryAuto = _categoryAuto;
    Navigator.of(context).pop(result);
  }

  Widget _label(String text, {String? tag}) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Text(text,
              style: theme.textTheme.labelLarge
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          if (tag != null) _FoundTag(text: tag),
        ],
      ),
    );
  }

  Widget _accountChips(AppState state, int? selected, ValueChanged<int?> pick) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: <Widget>[
        ChoiceChip(
          label: const Text('Cash'),
          selected: selected == null,
          onSelected: (_) => pick(null),
        ),
        for (final a in state.accounts)
          if (a.id != null)
            ChoiceChip(
              label: Text(a.name),
              selected: selected == a.id,
              onSelected: (_) => pick(a.id),
            ),
      ],
    );
  }

  Widget _kindTile(TransferKind k, IconData icon, String title, String sub,
      AppState state) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final on = _kind == k;
    return Semantics(
      button: true,
      selected: on,
      child: InkWell(
        onTap: () => _pickKind(k, state),
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          clipBehavior: Clip.none,
          fit: StackFit.passthrough,
          children: <Widget>[
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              constraints: const BoxConstraints(minHeight: 62),
              padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
              decoration: BoxDecoration(
                color: on ? scheme.secondaryContainer : scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: on ? scheme.primary : scheme.outlineVariant,
                  width: on ? 2 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(icon, size: 20,
                          color: on ? scheme.primary : scheme.onSurface),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(title,
                            style: theme.textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(sub,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
            if (on)
              Positioned(
                top: -6,
                right: -6,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    shape: BoxShape.circle,
                    border: Border.all(color: scheme.surface, width: 2),
                  ),
                  child: Icon(Icons.check, size: 13, color: scheme.onPrimary),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _kindDetails(AppState state) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    switch (_kind) {
      case null:
        return <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 10, left: 4),
            child: Text('Pick one to finish.', style: muted),
          ),
        ];
      case TransferKind.spend:
        return <Widget>[..._typeChips(), ..._noteField()];
      case TransferKind.lent:
        return <Widget>[
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text.rich(TextSpan(children: <InlineSpan>[
                TextSpan(
                    text: _d.person,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const TextSpan(text: ' goes to '),
                const TextSpan(
                    text: 'Owed › Owed to me',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                const TextSpan(text: '. Tap Collect when they pay you back.'),
              ])),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              alignment: Alignment.centerLeft,
            ),
            onPressed: _pickDue,
            icon: const Icon(Icons.event_outlined),
            label: Text(_dueDate == null
                ? 'Pay back by (optional)'
                : 'Pay back by ${shortDayLabel(DateTime.parse(_dueDate!))}'),
          ),
        ];
      case TransferKind.paidBack:
        final owed = _owedItems(state);
        if (owed.isEmpty) {
          return <Widget>[
            Padding(
              padding: const EdgeInsets.only(top: 12, left: 4),
              child: Text(
                  'Nothing in Owed › I owe yet. Add it there first, or pick '
                  'another option.',
                  style: muted),
            ),
          ];
        }
        final picked = owed.where(_isPicked).firstOrNull;
        final amount = parseCentavos(_amount.text) ?? 0;
        return <Widget>[
          _label('Who did you pay back?'),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                for (var i = 0; i < owed.length; i++) ...<Widget>[
                  if (i > 0) const Divider(height: 1, indent: 52),
                  ListTile(
                    leading: Icon(
                      _isPicked(owed[i])
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: _isPicked(owed[i])
                          ? theme.colorScheme.primary
                          : null,
                    ),
                    title: Text(owed[i].name),
                    subtitle: Text('${peso(owed[i].left)} left'),
                    onTap: () => setState(() {
                      _paidLoanId = owed[i].loanId;
                      _debtId = owed[i].debtId;
                    }),
                  ),
                ],
              ],
            ),
          ),
          if (picked != null && amount > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 4),
              child: Text(
                picked.left - amount <= 0
                    ? 'That pays it in full.'
                    : '${peso(picked.left - amount)} left after this.',
                style: muted,
              ),
            ),
        ];
      case TransferKind.own:
        final to = matchToAccount(_d.guess.transfer, state.accounts);
        final toName = _d.guess.transfer?.recipientBank;
        return <Widget>[
          _label('To',
              tag: to != null && toName != null ? '$toName on the receipt' : null),
          _accountChips(
              state, _toAccountId, (id) => setState(() => _toAccountId = id)),
          Padding(
            padding: const EdgeInsets.only(top: 8, left: 4),
            child: Text('Not counted as spending.', style: muted),
          ),
        ];
    }
  }

  List<Widget> _typeChips() => <Widget>[
        _label('Type'),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: <Widget>[
            if (_d.match != null &&
                (!_d.asksKind || !_d.match!.candidate.isLoan))
              ChoiceChip(
                label: Text(_d.match!.label),
                selected: _type == _d.match!.type,
                onSelected: (_) => setState(() => _type = _d.match!.type),
              ),
            ChoiceChip(
              label: const Text('Daily'),
              selected: _type == EntryType.daily,
              onSelected: (_) => setState(() => _type = EntryType.daily),
            ),
            ChoiceChip(
              label: const Text('One-time'),
              selected: _type == EntryType.oneTime,
              onSelected: (_) => setState(() => _type = EntryType.oneTime),
            ),
          ],
        ),
      ];

  List<Widget> _noteField() {
    final fromReceipt = _d.guess.store != null &&
        _note.text.trim() == _d.guess.store;
    final spend = _type == EntryType.daily || _type == EntryType.oneTime;
    return <Widget>[
      if (spend) ...<Widget>[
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
      const SizedBox(height: 14),
      TextField(
        controller: _note,
        onChanged: (text) => setState(() {
          if (_categoryAuto) {
            _category = AppScope.read(context).suggestCategory(text);
          }
        }),
        decoration: InputDecoration(
          labelText: 'Note',
          border: const OutlineInputBorder(),
          suffixIcon: fromReceipt
              ? const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: _FoundTag(text: 'From the receipt'),
                )
              : null,
          suffixIconConstraints: const BoxConstraints(minHeight: 0),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = AppScope.of(context);
    final noDate = _date == null;
    final (warnBg, warnFg) =
        _statusColors(ImportStatus.needsFix, theme.brightness);
    final needsKind = _d.asksKind && _kind == null;
    final needsDebt = _kind == TransferKind.paidBack &&
        _debtId == null &&
        _paidLoanId == null;
    final blocked = needsKind || needsDebt;
    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Photo ${widget.position} of ${widget.total}',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Semantics(
                  button: true,
                  label: 'See the photo big',
                  child: GestureDetector(
                    onTap: _showPhoto,
                    child: Container(
                      width: 104,
                      height: 136,
                      decoration: BoxDecoration(
                        color: Colors.black,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Image.file(File(_d.photoPath),
                          fit: BoxFit.cover, alignment: Alignment.topCenter),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      _StatusPill(
                          status: widget.review.status,
                          text: widget.review.reason),
                      const SizedBox(height: 6),
                      Text('Tap the photo to see it big.',
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            AmountField(
              controller: _amount,
              label: 'Amount',
              errorText: _amountError,
              onChanged: (_) => setState(() => _amountError = null),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                alignment: Alignment.centerLeft,
                backgroundColor: noDate ? warnBg : null,
                foregroundColor: noDate ? warnFg : null,
                side: noDate ? BorderSide(color: warnFg, width: 2) : null,
              ),
              onPressed: _pickDate,
              icon: const Icon(Icons.event_outlined),
              label: Text(noDate
                  ? 'Pick the date on the receipt'
                  : shortDayLabel(_date!)),
            ),
            _label('From', tag: _accountHint),
            _accountChips(state, _accountId, (id) => setState(() {
                  _accountId = id;
                  _accountHint = null;
                })),
            if (_d.asksKind) ...<Widget>[
              _label('What was this?'),
              // Two by two; tiles in a row share the taller one's height.
              for (final pair in <List<Widget>>[
                <Widget>[
                  _kindTile(TransferKind.spend, Icons.shopping_cart_outlined,
                      'A spend', 'Bought something', state),
                  _kindTile(TransferKind.lent, Icons.volunteer_activism_outlined,
                      'Lent to $_first', 'Owed to me', state),
                ],
                <Widget>[
                  _kindTile(TransferKind.paidBack, Icons.handshake_outlined,
                      'Paid $_first back', 'I owed them', state),
                  _kindTile(TransferKind.own, Icons.swap_horiz,
                      'To my own account', 'Moving my money', state),
                ],
              ]) ...<Widget>[
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Expanded(child: pair[0]),
                      const SizedBox(width: 8),
                      Expanded(child: pair[1]),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
              ..._kindDetails(state),
            ] else ...<Widget>[
              ..._typeChips(),
              ..._noteField(),
            ],
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                Expanded(
                  flex: 2,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                        padding: const EdgeInsets.symmetric(horizontal: 12)),
                    onPressed: () => _done(_FixResult.leaveOut),
                    child: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('Leave it out', maxLines: 1, softWrap: false),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 3,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52)),
                    onPressed:
                        blocked ? null : () => _done(_FixResult.saveAndNext),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        needsKind
                            ? 'Pick what this was'
                            : needsDebt
                                ? 'Pick who you paid'
                                : widget.total == 1
                                    ? 'Save'
                                    : 'Save and next',
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (widget.total > 1)
              TextButton(
                onPressed: blocked ? null : () => _done(_FixResult.save),
                child: const Text('Save and go back to the list'),
              ),
          ],
        ),
      ),
    );
  }
}

/// "✦ Sent via BPI": what the app read from the receipt.
class _FoundTag extends StatelessWidget {
  const _FoundTag({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.auto_awesome, size: 12, color: scheme.primary),
          const SizedBox(width: 4),
          Text(text,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: scheme.primary)),
        ],
      ),
    );
  }
}

/// After adding: how many went in, the total by type, what was left out,
/// what it did to cash and Safe to spend, with Undo all.
class _SummaryPage extends StatefulWidget {
  const _SummaryPage({
    required this.ids,
    required this.entries,
    required this.leftOut,
    required this.duplicates,
    required this.first,
    required this.last,
    required this.cashBefore,
    required this.safeBefore,
    this.debtIds = const <int>[],
  });

  final List<int> ids;

  /// Owed to me items made from transfers (Lent to …); Undo all removes them.
  final List<int> debtIds;
  final List<Entry> entries;
  final int leftOut;
  final int duplicates;
  final DateTime first;
  final DateTime last;
  final int cashBefore;
  final String safeBefore;

  @override
  State<_SummaryPage> createState() => _SummaryPageState();
}

class _SummaryPageState extends State<_SummaryPage> {
  bool _busy = false;

  Future<void> _undo() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove all ${widget.entries.length} entries?'),
        content: const Text('They and their photos are removed, as if you '
            'never added them.'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep them'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remove all'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final state = AppScope.read(context);
    await state.deleteEntriesById(widget.ids);
    for (final id in widget.debtIds) {
      final d = state.debtById(id);
      if (d != null) await state.deleteDebt(d);
    }
    if (!mounted) return;
    showMessage(context, 'Removed ${widget.entries.length} entries.');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = AppScope.of(context);
    final daily = widget.entries.where((e) => e.type == EntryType.daily);
    final oneTime = widget.entries.where((e) => e.type == EntryType.oneTime);
    final payments = widget.entries.where((e) =>
        e.type == EntryType.loanPayment || e.type == EntryType.bill);
    final lent = widget.entries.where((e) => e.type == EntryType.lent);
    final paidBack = widget.entries.where((e) =>
        e.type == EntryType.repaid || e.type == EntryType.collected);
    final moved = widget.entries.where((e) => e.type == EntryType.transfer);
    int sum(Iterable<Entry> es) => es.fold<int>(0, (s, e) => s + e.amount);
    final total = sum(daily) + sum(oneTime) + sum(payments);
    final safeNow = _safeText(state.safeToSpendNow);
    Widget line(String left, Widget right) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: <Widget>[
              Expanded(child: Text(left, style: theme.textTheme.bodyLarge)),
              right,
            ],
          ),
        );
    Widget money(int c) => Text(
          peso(-c),
          style: theme.textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600, color: debtColor(context)),
        );
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 40, 16, 24),
            children: <Widget>[
              Center(
                child: CircleAvatar(
                  radius: 32,
                  backgroundColor: theme.colorScheme.primary,
                  child: Icon(Icons.check,
                      size: 34, color: theme.colorScheme.onPrimary),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Added ${widget.entries.length} '
                '${widget.entries.length == 1 ? 'entry' : 'entries'}',
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                '${total > 0 ? '${peso(-total)} spent, ' : ''}'
                '${_shortRange(widget.first, widget.last)}',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 24),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Column(
                    children: <Widget>[
                      if (daily.isNotEmpty)
                        line('Daily · ${daily.length}', money(sum(daily))),
                      if (oneTime.isNotEmpty)
                        line('One-time · ${oneTime.length}', money(sum(oneTime))),
                      if (payments.isNotEmpty)
                        line('Loan and bill payments · ${payments.length}',
                            money(sum(payments))),
                      if (lent.isNotEmpty)
                        line('Lent · ${lent.length} (in Owed)',
                            money(sum(lent))),
                      if (paidBack.isNotEmpty)
                        line('Paid back · ${paidBack.length}',
                            money(sum(paidBack))),
                      if (moved.isNotEmpty)
                        line('Moved to my accounts · ${moved.length}',
                            Text(peso(sum(moved)),
                                style: theme.textTheme.bodyLarge
                                    ?.copyWith(fontWeight: FontWeight.w600))),
                      if (widget.leftOut > 0)
                        line(
                          'Left out · ${widget.leftOut}'
                          '${widget.duplicates > 0 ? ' (${widget.duplicates} duplicate${widget.duplicates == 1 ? '' : 's'})' : ''}',
                          Text('not added',
                              style: theme.textTheme.bodyLarge?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant)),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('What changed',
                          style: theme.textTheme.labelLarge?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant)),
                      const SizedBox(height: 6),
                      Text(
                        'Cash on hand ${peso(widget.cashBefore)} → '
                        '${peso(state.cashNow)}',
                        style: theme.textTheme.bodyLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Safe to spend $safeNow (was ${widget.safeBefore})',
                        style: theme.textTheme.bodyLarge,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Row(
              children: <Widget>[
                Expanded(
                  flex: 2,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(54),
                        padding: const EdgeInsets.symmetric(horizontal: 12)),
                    onPressed: _busy ? null : _undo,
                    child: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('Undo all', maxLines: 1, softWrap: false),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 3,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(54)),
                    onPressed:
                        _busy ? null : () => Navigator.of(context).pop(),
                    child: const Text('Done'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "₱1,240 a day" or "₱21,099 short", for What changed.
String _safeText(SafeToSpend s) => s.short
    ? '${peso(-s.budget ~/ 100 * 100)} short'
    : '${peso(s.perDay ~/ 100 * 100)} a day';
