import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../data/backup.dart';
import '../data/csv_file.dart';
import '../data/photos.dart';
import '../data/repository.dart';
import '../domain/accounts.dart';
import '../domain/budget.dart';
import '../domain/dates.dart';
import '../domain/daily_result.dart';
import '../domain/debts.dart';
import '../domain/models.dart';
import '../domain/money.dart';
import '../domain/receipt_match.dart';
import '../domain/reminders.dart';
import '../domain/bill_schedule.dart';
import '../domain/calc.dart';
import '../domain/categories.dart';
import '../domain/statements.dart';
import '../domain/csv_export.dart';
import '../domain/summary.dart';
import '../domain/weeks.dart';

/// Thrown for actions the rules forbid (e.g. deleting a bill with entries).
class ActionNotAllowed implements Exception {
  const ActionNotAllowed(this.message);
  final String message;

  @override
  String toString() => message;
}

/// What to do with an entry's photo when saving it.
enum PhotoChange { keep, replace, remove }

/// The single app-wide state object. Holds the selected month, every loaded
/// row and the computed summary. All writes go through here so totals stay
/// fresh.
/// A win worth a small celebration: a loan paid off, someone paying you
/// back in full.
class Celebration {
  const Celebration({required this.title, required this.message});

  final String title;
  final String message;
}

class AppState extends ChangeNotifier {
  /// Set when a payment finishes off a loan or a debt; the home screen
  /// shows it and clears it.
  final ValueNotifier<Celebration?> celebration =
      ValueNotifier<Celebration?>(null);

  /// Redraws every screen (amounts were hidden or shown).
  void refreshView() => notifyListeners();

  AppState({
    required Repository repository,
    required PhotoStore photos,
    required BackupService backup,
  })  : _repo = repository,
        _photos = photos,
        _backup = backup;

  final Repository _repo;
  final PhotoStore _photos;
  final BackupService _backup;

  PhotoStore get photos => _photos;

  DateTime _month = startOfMonth(DateTime.now());
  List<Bill> _bills = const <Bill>[];
  List<Loan> _loans = const <Loan>[];
  List<IncomeSource> _incomes = const <IncomeSource>[];
  List<PayAccount> _accounts = const <PayAccount>[];
  List<Debt> _debts = const <Debt>[];
  Map<String, String> _settings = const <String, String>{};
  Map<int, int> _debtPaid = const <int, int>{};
  List<Entry> _entries = const <Entry>[];
  MonthSummary _summary = MonthSummary.empty(monthKey(DateTime.now()));
  Map<int, int> _loanTotals = const <int, int>{};
  Map<int, int> _savedSoFar = const <int, int>{};
  Map<int, int> _balances = const <int, int>{cashKey: 0};
  Map<int, FundBalance> _funds = const <int, FundBalance>{};
  bool _loaded = false;

  bool get loaded => _loaded;
  DateTime get month => _month;
  String get monthKeyValue => monthKey(_month);
  List<Bill> get bills => _bills;
  List<Bill> get activeBills => _bills.where((b) => b.active).toList();
  List<Bill> get archivedBills => _bills.where((b) => !b.active).toList();

  /// Bills that are not savings, for the Bills section.
  List<Bill> get activePayBills =>
      _bills.where((b) => b.active && !b.savings).toList();
  List<Bill> get archivedPayBills =>
      _bills.where((b) => !b.active && !b.savings).toList();

  /// Savings, for the Savings section.
  List<Bill> get activeSavings =>
      _bills.where((b) => b.active && b.savings).toList();
  List<Bill> get archivedSavings =>
      _bills.where((b) => !b.active && b.savings).toList();

  /// What a savings fund holds now: everything set aside, minus what was
  /// taken out, plus what was put back.
  int savedSoFarOf(Bill bill) => fundOf(bill).balance;

  /// Everything ever set aside for [bill], before anything was taken out.
  int setAsideTotalOf(Bill bill) =>
      bill.id == null ? 0 : (_savedSoFar[bill.id] ?? 0);

  // Accounts and savings funds

  PayAccount? accountById(int? id) {
    if (id == null) return null;
    for (final a in _accounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// "Cash" for null, else the account's name.
  String accountName(int? id) => accountById(id)?.name ?? 'Cash';

  /// Balance of an account (null = Cash) up to today, in pesos.
  int balanceOf(int? accountId) => _balances[accountId ?? cashKey] ?? 0;

  /// Every account's balance added up: the same as [cashNow].
  int get accountsTotal =>
      _balances.values.fold<int>(0, (sum, v) => sum + v);

  FundBalance fundOf(Bill bill) =>
      bill.id == null ? const FundBalance() : (_funds[bill.id] ?? const FundBalance());

  /// Everything in every savings fund.
  int get savingsTotal =>
      _funds.values.fold<int>(0, (sum, f) => sum + f.balance);

  /// Savings funds that are owed money taken out, most owed first.
  List<Bill> get fundsOwed {
    final out = <Bill>[
      for (final b in _bills)
        if (b.savings && fundOf(b).owed > 0) b,
    ]..sort((a, b) => fundOf(b).owed.compareTo(fundOf(a).owed));
    return out;
  }

  int get savingsOwedTotal =>
      fundsOwed.fold<int>(0, (sum, b) => sum + fundOf(b).owed);

  /// Keeps a copy of a receipt photo with the app's photos; null when
  /// there's none.
  Future<String?> _keepPhoto(String? path) async =>
      path == null ? null : await _photos.importFile(path);

  /// Moves [amount] from one account to another (null = Cash). Returns the
  /// new entry's id.
  Future<int> transferMoney({
    required int? from,
    required int? to,
    required int amount,
    int? usdAmount,
    String note = '',
    String? date,
    String? photoPath,
  }) async {
    if (from == to) {
      throw const ActionNotAllowed('Pick two different accounts.');
    }
    if (amount <= 0) throw const ActionNotAllowed('Enter an amount above ₱0');
    final photo = await _keepPhoto(photoPath);
    final id = await _repo.insertEntry(Entry(
      type: EntryType.transfer,
      amount: amount,
      note: note.trim(),
      date: date ?? todayKey(),
      accountId: from,
      toAccountId: to,
      usdAmount: usdAmount,
      photo: photo,
      createdAt: DateTime.now().toIso8601String(),
    ));
    await _reloadEntries();
    return id;
  }

  /// Takes [amount] out of [fund] into an account (null = Cash). With
  /// [putBack], it is owed back to the fund.
  Future<void> takeFromSavings(
    Bill fund, {
    required int amount,
    required int? into,
    required bool putBack,
    String? date,
  }) async {
    if (fund.id == null) return;
    if (amount <= 0) throw const ActionNotAllowed('Enter an amount above ₱0');
    final has = fundOf(fund).balance;
    if (amount > has) {
      throw ActionNotAllowed(
          '${fund.name} only has ${formatPeso(has)}.');
    }
    await _repo.insertEntry(Entry(
      type: EntryType.savingsTake,
      amount: amount,
      date: date ?? todayKey(),
      billId: fund.id,
      accountId: into,
      owed: putBack,
      createdAt: DateTime.now().toIso8601String(),
    ));
    await _reloadEntries();
  }

  /// Puts [amount] back into [fund] from an account (null = Cash).
  Future<void> putBackToSavings(
    Bill fund, {
    required int amount,
    required int? from,
    String? date,
  }) async {
    if (fund.id == null) return;
    if (amount <= 0) throw const ActionNotAllowed('Enter an amount above ₱0');
    await _repo.insertEntry(Entry(
      type: EntryType.savingsBack,
      amount: amount,
      date: date ?? todayKey(),
      billId: fund.id,
      accountId: from,
      createdAt: DateTime.now().toIso8601String(),
    ));
    await _reloadEntries();
  }

  /// "Keep it": what was taken from [fund] is no longer owed back.
  Future<void> keepTaken(Bill fund) async {
    for (final e in _entries) {
      if (e.type == EntryType.savingsTake && e.billId == fund.id && e.owed) {
        await _repo.updateEntry(e.copyWith(owed: false));
      }
    }
    await _reloadEntries();
  }

  /// Every entry except money set aside for savings: what the Spending
  /// chart counts.
  List<Entry> get spendingEntries {
    final ids = savingsBillIds(_bills);
    if (ids.isEmpty) return _entries;
    return <Entry>[
      for (final e in _entries)
        if (!isSavingsEntry(e, ids)) e,
    ];
  }
  List<Loan> get loans => _loans;
  List<IncomeSource> get incomes => _incomes;
  List<PayAccount> get accounts => _accounts;
  List<IncomeSource> get activeIncomes =>
      _incomes.where((i) => i.active).toList();
  List<IncomeSource> get archivedIncomes =>
      _incomes.where((i) => !i.active).toList();

  /// [f] split into the fixed blocks 1–7, 8–14, 15–21 and 22–end.
  List<WeekBlock> weeksFor(ForecastMonth f) => weekBlocks(
        forecast: f,
        entries: _entries,
        bills: _bills,
        loans: _loans,
        incomes: _incomes,
        today: DateTime.now(),
      );

  /// Bills and loan payments still to pay this month and next, on their
  /// due days (items with no due day are left out). Used for reminders.
  List<DueItem> get upcomingDues {
    final now = DateTime.now();
    final months = forecastMonths(
      fromMonth: currentMonthKey,
      toMonth: monthKey(DateTime(now.year, now.month + 1, 1)),
      entries: _entries,
      bills: _bills,
      loans: _loans,
      incomes: _incomes,
    );
    final out = <DueItem>[];
    for (final f in months) {
      final first = parseMonthKey(f.month);
      for (final block in weeksFor(f)) {
        for (final item in block.items) {
          if (item.kind == WeekItemKind.income || !item.dayKnown) continue;
          out.add(DueItem(
            date: DateTime(first.year, first.month, item.day),
            label: item.label,
            amount: -item.amount,
          ));
        }
      }
    }
    return out;
  }

  /// Loans still being paid and active bills, for matching a scanned
  /// receipt to the payment it is.
  List<PaymentCandidate> get paymentCandidates => <PaymentCandidate>[
        for (final l in _loans)
          if (l.id != null && loanBalanceOf(l) > 0)
            PaymentCandidate.loan(
              id: l.id!,
              name: l.name,
              expected: loanPaymentSuggestion(l),
            ),
        for (final b in _bills)
          if (b.id != null && b.active)
            PaymentCandidate.bill(id: b.id!, name: b.name, expected: b.amount),
      ];

  /// Active bills with no due day (counted on the 1st or today).
  List<Bill> get billsWithoutDueDay => <Bill>[
        for (final b in _bills)
          if (b.active && !billHasDueDay(b)) b,
      ];

  /// Loans with a balance and no due day (counted on the 1st or today).
  List<Loan> get loansWithoutDueDay => <Loan>[
        for (final l in _loans)
          if (l.dueDay == null && loanBalanceOf(l) > 0) l,
      ];

  int get missingDueDays =>
      billsWithoutDueDay.length + loansWithoutDueDay.length;

  /// Which items were missing a due day when "Later" was tapped. The banner
  /// stays hidden until that list changes or the app restarts.
  String? _dueDayNudgeHiddenFor;

  String get _dueDayNudgeKey => <String>[
        for (final b in billsWithoutDueDay) 'b${b.id}',
        for (final l in loansWithoutDueDay) 'l${l.id}',
      ].join(',');

  /// True when the "needs a due day" banner should show.
  bool get showDueDayNudge =>
      missingDueDays > 0 && _dueDayNudgeHiddenFor != _dueDayNudgeKey;

  /// "Later" on the due-day banner.
  void hideDueDayNudge() {
    _dueDayNudgeHiddenFor = _dueDayNudgeKey;
    notifyListeners();
  }

  /// Gives bills and loans their due day of the month (id -> 1–31).
  Future<void> setDueDays({
    Map<int, int> bills = const <int, int>{},
    Map<int, int> loans = const <int, int>{},
  }) async {
    final now = DateTime.now();
    for (final entry in bills.entries) {
      final b = billById(entry.key);
      if (b == null) continue;
      await _repo.updateBill(b.copyWith(
          startDate: startDateForDueDay(b, entry.value, _entries, now)));
    }
    for (final entry in loans.entries) {
      final l = loanById(entry.key);
      if (l == null) continue;
      await _repo.updateLoan(l.copyWith(dueDay: entry.value));
    }
    _bills = await _repo.bills();
    _loans = await _repo.loans();
    _recompute();
  }

  /// "Can I afford this?" for [amount] centavos on [date].
  AffordResult affordCheck(int amount, DateTime date) => canAfford(
        amount: amount,
        date: date,
        today: DateTime.now(),
        entries: _entries,
        bills: _bills,
        loans: _loans,
        incomes: _incomes,
      );

  /// First day after [from] (up to 2 months) when spending [amount] is safe.
  DateTime? earliestAffordableDay(int amount, DateTime from) =>
      earliestAffordable(
        amount: amount,
        from: from,
        today: DateTime.now(),
        entries: _entries,
        bills: _bills,
        loans: _loans,
        incomes: _incomes,
      );

  /// What can be spent each day until the next payday.
  SafeToSpend get safeToSpendNow => safeToSpend(
        today: DateTime.now(),
        entries: _entries,
        bills: _bills,
        loans: _loans,
        incomes: _incomes,
      );

  /// Cash right now: everything recorded up to and including today.
  int get cashNow {
    final today = todayKey();
    var total = 0;
    for (final e in _entries) {
      if (e.date.compareTo(today) <= 0) total += signedAmount(e);
    }
    return total;
  }

  /// Records the difference between [actual] and the app's balance for an
  /// account (null = Cash) as an adjustment dated today, so the app matches
  /// the wallet or the bank app. Returns the signed difference; 0 means it
  /// already matched and nothing was added.
  Future<int> countAccount(int? accountId, int actual) async {
    final diff = actual - balanceOf(accountId);
    if (diff == 0) return 0;
    await saveEntry(Entry(
      type: diff > 0 ? EntryType.adjustIn : EntryType.adjustOut,
      amount: diff.abs(),
      note: accountId == null ? 'Cash count' : '${accountName(accountId)} count',
      date: todayKey(),
      accountId: accountId,
      createdAt: DateTime.now().toIso8601String(),
    ));
    return diff;
  }

  /// The month that holds today.
  String get currentMonthKey => monthKey(DateTime.now());

  /// "If everything is paid" forecast for the selected month, chained from
  /// the current month. Null for months before the current one.
  ForecastMonth? get forecast {
    final months = forecastMonths(
      fromMonth: currentMonthKey,
      toMonth: monthKeyValue,
      entries: _entries,
      bills: _bills,
      loans: _loans,
      incomes: _incomes,
    );
    return months.isEmpty ? null : months.last;
  }
  List<Entry> get allEntries => _entries;
  MonthSummary get summary => _summary;

  /// Entries in the selected month, newest first.
  List<Entry> get monthEntries {
    final key = monthKeyValue;
    return _entries.where((e) => isInMonth(e.date, key)).toList();
  }

  int loanPaid(Loan loan) => loan.id == null ? 0 : (_loanTotals[loan.id] ?? 0);
  int loanBalanceOf(Loan loan) => loanBalance(loan, _loanTotals);

  /// Still due on [loan] in the selected month.
  int loanDueOf(Loan loan) =>
      loan.id == null ? 0 : (_summary.loanDues[loan.id] ?? 0);

  /// Amount to put in a payment for [loan]: due this month, else the next
  /// installment.
  int loanPaymentSuggestion(Loan loan) =>
      suggestedLoanPayment(loan, loanDueOf(loan), loanBalanceOf(loan));

  /// Due and paid counts for [bill] in the selected month, or null when it
  /// is archived.
  BillStatus? billStatusOf(Bill bill) =>
      bill.id == null ? null : _summary.billStatus[bill.id];

  Bill? billById(int? id) {
    if (id == null) return null;
    for (final b in _bills) {
      if (b.id == id) return b;
    }
    return null;
  }

  IncomeSource? incomeById(int? id) {
    if (id == null) return null;
    for (final i in _incomes) {
      if (i.id == id) return i;
    }
    return null;
  }

  Loan? loanById(int? id) {
    if (id == null) return null;
    for (final l in _loans) {
      if (l.id == id) return l;
    }
    return null;
  }

  Entry? entryById(int id) {
    for (final e in _entries) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// Display title for an entry: its note, else the bill/loan name, else the
  /// type label.
  String titleFor(Entry e) {
    if (e.type.isTransfer) {
      return '${accountName(e.accountId)} → ${accountName(e.toAccountId)}';
    }
    if (e.type.isDebtMove) {
      final who = debtById(e.debtId)?.name ?? 'someone';
      switch (e.type) {
        case EntryType.lent:
          return 'Lent to $who';
        case EntryType.collected:
          return 'Collected from $who';
        case EntryType.borrowed:
          return 'Borrowed from $who';
        default:
          return 'Paid back $who';
      }
    }
    if (e.type.isSavingsMove) {
      final fund = billById(e.billId)?.name ?? 'savings';
      return e.type == EntryType.savingsTake
          ? 'From $fund'
          : 'Put back to $fund';
    }
    if (e.note.trim().isNotEmpty) return e.note.trim();
    if (e.type == EntryType.bill) {
      final b = billById(e.billId);
      if (b != null) return b.name;
    }
    if (e.type.needsLoan) {
      final l = loanById(e.loanId);
      if (l != null) return l.name;
    }
    if (e.type == EntryType.income) {
      final i = incomeById(e.incomeId);
      if (i != null) return i.name;
    }
    return e.type.label;
  }

  File? photoFile(Entry e) {
    final name = e.photo;
    if (name == null || !isSafePhotoName(name)) return null;
    return _photos.fileFor(name);
  }

  // Loading

  Future<void> load() async {
    _bills = await _repo.bills();
    _loans = await _repo.loans();
    _incomes = await _repo.incomes();
    _accounts = await _repo.accounts();
    _debts = await _repo.debts();
    _settings = await _repo.settings();
    _entries = await _repo.entries();
    _loaded = true;
    _recompute();
  }

  void _recompute() {
    _loanTotals = loanPaymentTotals(_entries);
    _savedSoFar = savedSoFar(_entries, _bills);
    _balances = accountBalances(_entries, upToDate: todayKey());
    _funds = fundBalances(_entries, _bills);
    _debtPaid = debtPaidTotals(_entries);
    _summary = computeSummary(
      month: monthKeyValue,
      entries: _entries,
      bills: _bills,
      loans: _loans,
      incomes: _incomes,
      debts: _debts,
    );
    notifyListeners();
  }

  // Month

  void showPreviousMonth() => _setMonth(addMonths(_month, -1));
  void showNextMonth() => _setMonth(addMonths(_month, 1));
  void showThisMonth() => _setMonth(startOfMonth(DateTime.now()));

  /// Jumps to month [m] (the month picker).
  void showMonth(DateTime m) => _setMonth(m);

  /// Months ("yyyy-MM") that have at least one entry, for the month picker.
  Set<String> get monthsWithEntries => <String>{
        for (final e in _entries)
          if (e.date.length >= 7) monthKeyOfDate(e.date),
      };

  void _setMonth(DateTime m) {
    _month = startOfMonth(m);
    _recompute();
  }

  // Entries

  /// Inserts or updates [entry]. When [photoChange] is replace, the image at
  /// [newPhotoPath] is copied into receipts first.
  Future<int> saveEntry(
    Entry entry, {
    PhotoChange photoChange = PhotoChange.keep,
    String? newPhotoPath,
  }) async {
    final previous = entry.id == null ? null : entryById(entry.id!);
    final loan = entry.type.needsLoan ? loanById(entry.loanId) : null;
    final loanLeftBefore = loan == null ? 0 : loanBalanceOf(loan);
    String? photo = previous?.photo;
    String? imported;
    if (photoChange == PhotoChange.replace && newPhotoPath != null) {
      imported = await _photos.importFile(newPhotoPath);
      photo = imported;
    } else if (photoChange == PhotoChange.remove) {
      photo = null;
    }

    final toSave = Entry(
      id: entry.id,
      type: entry.type,
      amount: entry.amount,
      note: entry.note.trim(),
      date: entry.date,
      billId: entry.type.needsBill ? entry.billId : null,
      loanId: entry.type.needsLoan ? entry.loanId : null,
      incomeId: entry.type == EntryType.income ? entry.incomeId : null,
      photo: photo,
      createdAt: entry.createdAt,
      accountId: entry.accountId,
      toAccountId: entry.type.isTransfer ? entry.toAccountId : null,
      usdAmount: entry.usdAmount,
      owed: entry.type == EntryType.savingsTake && entry.owed,
      debtId: entry.debtId,
      category: entry.category,
    );

    int id;
    try {
      if (toSave.id == null) {
        id = await _repo.insertEntry(toSave);
      } else {
        await _repo.updateEntry(toSave);
        id = toSave.id!;
      }
    } catch (_) {
      await _photos.delete(imported);
      rethrow;
    }

    final oldPhoto = previous?.photo;
    if (oldPhoto != null && oldPhoto != photo) {
      await _photos.delete(oldPhoto);
    }
    await _reloadEntries();
    if (loan != null &&
        entry.type == EntryType.loanPayment &&
        loanLeftBefore > 0 &&
        loanBalanceOf(loan) <= 0) {
      celebration.value = Celebration(
        title: 'Paid off!',
        message: 'That was the last payment on ${loan.name}.',
      );
    }
    return id;
  }

  /// A backup zip of this book in the temp folder (weekly backup).
  Future<File> makeBackupFile() => _backup.exportZip();

  /// Removes [entry]. With [keepPhoto], its photo file stays so Undo can
  /// bring the entry back whole; call [dropPhoto] once Undo is gone.
  Future<void> deleteEntry(Entry entry, {bool keepPhoto = false}) async {
    final id = entry.id;
    if (id == null) return;
    await _repo.deleteEntry(id);
    if (!keepPhoto) await _photos.delete(entry.photo);
    await _reloadEntries();
  }

  /// Undo a delete: puts [entry] back with its old id and photo.
  Future<void> restoreEntry(Entry entry) async {
    await _repo.insertEntry(entry);
    await _reloadEntries();
  }

  /// Deletes a photo file kept for Undo, once Undo is no longer offered.
  Future<void> dropPhoto(String? photo) async {
    if (photo == null) return;
    if (_entries.any((e) => e.photo == photo)) return;
    await _photos.delete(photo);
  }

  /// Adds several new entries at once ("Choose photos"), each with its
  /// photo copied into receipts. Returns the new ids, for Undo all.
  Future<List<int>> addEntries(List<Entry> entries, List<String?> photoPaths) async {
    final ids = <int>[];
    try {
      for (var i = 0; i < entries.length; i++) {
        final e = entries[i];
        final path = i < photoPaths.length ? photoPaths[i] : null;
        final photo = path == null ? null : await _photos.importFile(path);
        try {
          ids.add(await _repo.insertEntry(Entry(
            type: e.type,
            amount: e.amount,
            note: e.note.trim(),
            date: e.date,
            photo: photo,
            billId: e.billId,
            loanId: e.loanId,
            createdAt: e.createdAt,
            accountId: e.accountId,
            category: e.category,
          )));
        } catch (_) {
          await _photos.delete(photo);
          rethrow;
        }
      }
    } finally {
      await _reloadEntries();
    }
    return ids;
  }

  /// Removes the entries with [ids] and their photos (Undo all).
  Future<void> deleteEntriesById(List<int> ids) async {
    for (final id in ids) {
      final e = entryById(id);
      if (e == null) continue;
      await _repo.deleteEntry(id);
      await _photos.delete(e.photo);
    }
    await _reloadEntries();
  }

  Future<void> _reloadEntries() async {
    _entries = await _repo.entries();
    _recompute();
  }

  // Bills

  Future<void> saveBill(Bill bill) async {
    if (bill.id == null) {
      await _repo.insertBill(bill);
    } else {
      await _repo.updateBill(bill);
    }
    await _reloadBills();
  }

  /// Moves [bill] between Bills and Savings. Its payments stay linked.
  Future<void> setBillSavings(Bill bill, bool savings) async {
    await _repo.updateBill(bill.copyWith(savings: savings));
    await _reloadBills();
  }

  Future<void> setBillActive(Bill bill, bool active) async {
    await _repo.updateBill(bill.copyWith(active: active));
    await _reloadBills();
  }

  /// Deletes a bill that has no entries. Throws [ActionNotAllowed] otherwise.
  Future<void> deleteBill(Bill bill) async {
    final id = bill.id;
    if (id == null) return;
    if (await _repo.billHasEntries(id)) {
      throw ActionNotAllowed(bill.savings
          ? 'Money was set aside for this, so it can only be archived.'
          : 'This bill has payments, so it can only be archived.');
    }
    await _repo.deleteBill(id);
    await _reloadBills();
  }

  Future<void> _reloadBills() async {
    _bills = await _repo.bills();
    _recompute();
  }

  // Payment accounts (QR codes)

  /// Inserts or updates [account]. [photoChange] works as in [saveEntry].
  Future<void> saveAccount(
    PayAccount account, {
    PhotoChange photoChange = PhotoChange.keep,
    String? newPhotoPath,
  }) async {
    PayAccount? previous;
    for (final a in _accounts) {
      if (a.id != null && a.id == account.id) previous = a;
    }
    String? photo = previous?.photo;
    String? imported;
    if (photoChange == PhotoChange.replace && newPhotoPath != null) {
      imported = await _photos.importFile(newPhotoPath);
      photo = imported;
    } else if (photoChange == PhotoChange.remove) {
      photo = null;
    }
    final toSave = account.copyWith(photo: photo, clearPhoto: photo == null);
    try {
      if (toSave.id == null) {
        await _repo.insertAccount(toSave);
      } else {
        await _repo.updateAccount(toSave);
      }
    } catch (_) {
      await _photos.delete(imported);
      rethrow;
    }
    final oldPhoto = previous?.photo;
    if (oldPhoto != null && oldPhoto != photo) {
      await _photos.delete(oldPhoto);
    }
    _accounts = await _repo.accounts();
    notifyListeners();
  }

  Future<void> deleteAccount(PayAccount account) async {
    final id = account.id;
    if (id == null) return;
    final used = _entries.any((e) => e.accountId == id || e.toAccountId == id);
    if (used) {
      throw const ActionNotAllowed(
          'This account has entries, so it can\'t be deleted. Move its '
          'money to another account first if you no longer use it.');
    }
    await _repo.deleteAccount(id);
    await _photos.delete(account.photo);
    _accounts = await _repo.accounts();
    notifyListeners();
  }

  File? accountPhotoFile(PayAccount account) {
    final name = account.photo;
    if (name == null || !isSafePhotoName(name)) return null;
    return _photos.fileFor(name);
  }

  // Monthly income sources

  Future<void> saveIncome(IncomeSource source) async {
    if (source.id == null) {
      await _repo.insertIncome(source);
    } else {
      await _repo.updateIncome(source);
    }
    await _reloadIncomes();
  }

  Future<void> setIncomeActive(IncomeSource source, bool active) async {
    await _repo.updateIncome(source.copyWith(active: active));
    await _reloadIncomes();
  }

  /// Deletes an income source that has never been received. Throws
  /// [ActionNotAllowed] otherwise.
  Future<void> deleteIncome(IncomeSource source) async {
    final id = source.id;
    if (id == null) return;
    if (await _repo.incomeHasEntries(id)) {
      throw const ActionNotAllowed(
          'This income has been received before, so it can only be archived.');
    }
    await _repo.deleteIncome(id);
    await _reloadIncomes();
  }

  Future<void> _reloadIncomes() async {
    _incomes = await _repo.incomes();
    _recompute();
  }

  // Everyday budget (daily and one-time spending)

  /// The monthly everyday budget in centavos, or null when not set.
  int? get everydayBudget {
    final v = int.tryParse(_settings['everyday_budget'] ?? '');
    return v == null || v <= 0 ? null : v;
  }

  /// One reminder at 80% (needs Reminders on).
  bool get budgetWarn => _settings['budget_warn'] != '0';

  /// The month ("yyyy-MM") the 80% reminder was last sent.
  String? get budgetWarnedMonth => _settings['budget_warned_month'];

  /// The selected month's budget, or null with no budget.
  BudgetStatus? get budget {
    final b = everydayBudget;
    if (b == null) return null;
    return budgetStatus(
      entries: _entries,
      month: monthKeyValue,
      budget: b,
      today: DateTime.now(),
    );
  }

  /// This month's budget whatever month is selected (widget, reminder).
  BudgetStatus? get budgetNow {
    final b = everydayBudget;
    if (b == null) return null;
    final now = DateTime.now();
    return budgetStatus(
        entries: _entries, month: monthKey(now), budget: b, today: now);
  }

  ({int lastMonth, int average}) get budgetHelp =>
      budgetHints(_entries, DateTime.now());

  /// Sets the budget (null removes it) and whether to warn at 80%.
  Future<void> setEverydayBudget(int? amount, {bool warn = true}) async {
    await _repo.setSetting(
        'everyday_budget', amount == null || amount <= 0 ? null : '$amount');
    await _repo.setSetting('budget_warn', warn ? '1' : '0');
    _settings = await _repo.settings();
    notifyListeners();
  }

  /// The daily result for [month] (default: the month shown) up to today.
  MonthResult dailyResultFor([String? month]) => dailyResults(
        month: month ?? monthKeyValue,
        today: DateTime.now(),
        entries: _entries,
        incomes: _incomes,
        bills: _bills,
        loans: _loans,
      );

  /// Store or note → category you picked for it (lower case keys).
  Map<String, String> get categoryMemory {
    final raw = _settings['category_memory'];
    if (raw == null || raw.isEmpty) return const <String, String>{};
    try {
      final json = jsonDecode(raw);
      if (json is Map) {
        return <String, String>{
          for (final e in json.entries)
            if (e.value is String) '${e.key}': e.value as String,
        };
      }
    } catch (_) {}
    return const <String, String>{};
  }

  /// The category for [note], from what you picked before or the store's
  /// name; null when it can't tell.
  ExpenseCategory? suggestCategory(String note) =>
      guessCategory(note, categoryMemory);

  /// Remembers [category] for [note] ("Jollibee" → Recreation) when it
  /// isn't what would be picked anyway.
  Future<void> rememberCategory(String note, ExpenseCategory category) async {
    final key = categoryKey(note);
    if (key.isEmpty) return;
    final memory = Map<String, String>.of(categoryMemory);
    if (guessCategory(note) == category) {
      if (memory.remove(key) == null) return;
    } else {
      if (memory[key] == category.dbValue) return;
      memory[key] = category.dbValue;
    }
    await _repo.setSetting('category_memory', jsonEncode(memory));
    _settings = await _repo.settings();
  }

  /// Income statement from [from] to [to] ("yyyy-MM-dd", both included).
  IncomeStatement incomeStatementFor(String from, String to) =>
      incomeStatement(
        entries: _entries,
        bills: _bills,
        incomes: _incomes,
        loans: _loans,
        from: from,
        to: to,
        memory: categoryMemory,
      );

  CashFlowStatement cashFlowFor(String from, String to) => cashFlowStatement(
        entries: _entries,
        bills: _bills,
        incomes: _incomes,
        from: from,
        to: to,
      );

  /// Balance sheet as of the end of [asOf] ("yyyy-MM-dd").
  BalanceSheet balanceSheetAt(String asOf) => balanceSheet(
        entries: _entries,
        bills: _bills,
        loans: _loans,
        debts: _debts,
        accounts: accounts,
        asOf: asOf,
      );

  /// The day money was last counted (Count my money), "yyyy-MM-dd".
  String? get lastCountDay => _settings['last_count'];

  /// Count my money: [counted] is what each account holds now (null =
  /// Cash). An account that went down becomes everyday spending, spread
  /// evenly over the days since the last count; one that went up is set
  /// with an adjustment. Returns the spending recorded.
  Future<int> saveCount(Map<int?, int> counted, {DateTime? now}) async {
    final today = now ?? DateTime.now();
    final last = lastCountDay;
    final from = last != null && isValidDateKey(last)
        ? parseDateKey(last).add(const Duration(days: 1))
        : today;
    final created = DateTime.now().toIso8601String();
    var spent = 0;
    final up = <int?, int>{};
    for (final entry in counted.entries) {
      final before = balanceOf(entry.key);
      final drop = before - entry.value;
      if (drop > 0) {
        spent += drop;
        for (final (day, amount) in spreadOverDays(drop, from, today)) {
          if (amount <= 0) continue;
          await _repo.insertEntry(Entry(
            type: EntryType.daily,
            amount: amount,
            date: dateKey(day),
            accountId: entry.key,
            note: countedNote,
            createdAt: created,
          ));
        }
      } else if (drop < 0) {
        up[entry.key] = entry.value;
      }
    }
    await _repo.setSetting('last_count', dateKey(today));
    _settings = await _repo.settings();
    await _reloadEntries();
    for (final e in up.entries) {
      await countAccount(e.key, e.value);
    }
    return spent;
  }

  /// First open in a new month after staying under the everyday budget:
  /// Coin pal cheers, once per month.
  Future<void> checkBudgetWin([DateTime? now]) async {
    final win = budgetWin(
      entries: _entries,
      budget: everydayBudget,
      now: now ?? DateTime.now(),
      cheeredMonth: _settings['budget_cheered_month'],
    );
    if (win == null) return;
    await _repo.setSetting('budget_cheered_month', win.month);
    _settings = await _repo.settings();
    const names = <String>['January', 'February', 'March', 'April', 'May',
      'June', 'July', 'August', 'September', 'October', 'November',
      'December'];
    final name = names[int.parse(win.month.substring(5, 7)) - 1];
    celebration.value = Celebration(
      title: 'Under budget!',
      message: 'You spent ${formatPeso(win.spent)} of your '
          '${formatPeso(everydayBudget!)} everyday budget in $name.',
    );
  }

  /// When the 80% reminder fires (ms since epoch), for [budgetWarnedMonth].
  int? get budgetWarnAt => int.tryParse(_settings['budget_warned_at'] ?? '');

  Future<void> markBudgetWarned(String month, int atMillis) async {
    await _repo.setSetting('budget_warned_month', month);
    await _repo.setSetting('budget_warned_at', '$atMillis');
    _settings = await _repo.settings();
  }

  // Owed: people and jobs

  List<Debt> get debts => _debts;

  Debt? debtById(int? id) {
    if (id == null) return null;
    for (final d in _debts) {
      if (d.id == id) return d;
    }
    return null;
  }

  int debtPaidOf(Debt d) => d.id == null ? 0 : (_debtPaid[d.id] ?? 0);
  int debtLeftOf(Debt d) => debtRemaining(d, _debtPaid);

  /// Still open, oldest first (the one waiting longest on top).
  List<Debt> openDebts({required bool toMe}) => <Debt>[
        for (final d in _debts.reversed)
          if (d.kind.toMe == toMe && debtLeftOf(d) > 0) d,
      ];

  /// Settled, newest first.
  List<Debt> settledDebts({required bool toMe}) => <Debt>[
        for (final d in _debts)
          if (d.kind.toMe == toMe && debtLeftOf(d) <= 0) d,
      ];

  int get owedToMe => owedToMeTotal(_debts, _debtPaid);

  /// What you owe people (not loans).
  int get iOwePeople => iOweTotal(_debts, _debtPaid);

  /// Every loan's balance.
  int get loansOwed {
    var total = 0;
    for (final l in _loans) {
      total += loanBalance(l, _loanTotals);
    }
    return total;
  }

  /// Cash on hand + savings + owed to you − loans − what you owe people.
  int get netWorth =>
      accountsTotal + savingsTotal + owedToMe - loansOwed - iOwePeople;

  /// Adds [debt]. Lent or borrowed money also moves [accountId] (null =
  /// Cash) on the day it started.
  Future<int> addDebt(Debt debt, {int? accountId, String? photoPath}) async {
    if (debt.amount <= 0) {
      throw const ActionNotAllowed('Enter an amount above ₱0');
    }
    if (debt.name.trim().isEmpty) {
      throw const ActionNotAllowed('Enter who it is');
    }
    final type = openingTypeFor(debt);
    final photo = type == null ? null : await _keepPhoto(photoPath);
    final id = await _repo.insertDebtWithEntry(
      debt.copyWith(name: debt.name.trim()),
      opening: type == null
          ? null
          : Entry(
              type: type,
              amount: debt.amount,
              date: debt.created,
              accountId: accountId,
              photo: photo,
              createdAt: DateTime.now().toIso8601String(),
            ),
    );
    _debts = await _repo.debts();
    await _reloadEntries();
    return id;
  }

  Future<void> updateDebt(Debt debt) async {
    await _repo.updateDebt(debt);
    _debts = await _repo.debts();
    _recompute();
  }

  /// Records [amount] collected from (or paid back to) [debt], into or out
  /// of [accountId] (null = Cash).
  /// Returns the new entry's id (null when [debt] isn't saved).
  Future<int?> payDebt(Debt debt, {
    required int amount,
    int? accountId,
    String? date,
    String? photoPath,
  }) async {
    if (debt.id == null) return null;
    if (amount <= 0) throw const ActionNotAllowed('Enter an amount above ₱0');
    final type = paymentTypeFor(debt);
    final leftBefore = debtLeftOf(debt);
    final photo = await _keepPhoto(photoPath);
    final id = await _repo.insertEntry(Entry(
      type: type,
      amount: amount,
      date: date ?? todayKey(),
      accountId: accountId,
      debtId: debt.id,
      note: type == EntryType.income || type == EntryType.oneTime
          ? debt.name
          : '',
      photo: photo,
      createdAt: DateTime.now().toIso8601String(),
    ));
    await _reloadEntries();
    if (leftBefore > 0 && debtLeftOf(debt) <= 0) {
      celebration.value = debt.kind.toMe
          ? Celebration(
              title: 'Paid back!',
              message: '${debt.name} paid back the last ${formatPeso(amount)}. '
                  'That’s ${formatPeso(debt.amount)} back with you.',
            )
          : Celebration(
              title: 'Paid off!',
              message: 'You’ve paid ${debt.name} back in full.',
            );
    }
    return id;
  }

  /// Deletes [debt] and everything recorded on it.
  Future<void> deleteDebt(Debt debt) async {
    final id = debt.id;
    if (id == null) return;
    await _repo.deleteDebtAndEntries(id);
    _debts = await _repo.debts();
    await _reloadEntries();
  }

  /// Entries on [debt], newest first.
  List<Entry> entriesOfDebt(Debt debt) => <Entry>[
        for (final e in _entries)
          if (e.debtId != null && e.debtId == debt.id) e,
      ];

  // Loans

  /// Inserts or updates [loan]. For a new loan with [addToCash], a "loan
  /// received" entry for the full amount is added today into [accountId]
  /// (null = Cash), so the money shows in your balance. [photoChange] works
  /// as in [saveEntry].
  Future<void> saveLoan(
    Loan loan, {
    bool addToCash = false,
    int? accountId,
    PhotoChange photoChange = PhotoChange.keep,
    String? newPhotoPath,
  }) async {
    final previous = loan.id == null ? null : loanById(loan.id);
    String? photo = previous?.photo;
    String? imported;
    if (photoChange == PhotoChange.replace && newPhotoPath != null) {
      imported = await _photos.importFile(newPhotoPath);
      photo = imported;
    } else if (photoChange == PhotoChange.remove) {
      photo = null;
    }
    final toSave = loan.copyWith(photo: photo, clearPhoto: photo == null);

    Entry? received;
    try {
      if (toSave.id == null) {
        received = addToCash
            ? Entry(
                type: EntryType.loanReceived,
                amount: toSave.principal,
                date: todayKey(),
                accountId: accountId,
                createdAt: DateTime.now().toIso8601String(),
              )
            : null;
        await _repo.insertLoanWithReceipt(toSave, received: received);
      } else {
        await _repo.updateLoan(toSave);
      }
    } catch (_) {
      await _photos.delete(imported);
      rethrow;
    }

    final oldPhoto = previous?.photo;
    if (oldPhoto != null && oldPhoto != photo) {
      await _photos.delete(oldPhoto);
    }
    if (received != null) _entries = await _repo.entries();
    await _reloadLoans();
  }

  File? loanPhotoFile(Loan loan) {
    final name = loan.photo;
    if (name == null || !isSafePhotoName(name)) return null;
    return _photos.fileFor(name);
  }

  /// Deletes a loan that has no payments, along with the money-received
  /// entry made when it was added. Throws [ActionNotAllowed] otherwise.
  Future<void> deleteLoan(Loan loan) async {
    final id = loan.id;
    if (id == null) return;
    if (await _repo.loanHasPayments(id)) {
      throw const ActionNotAllowed(
          'This loan has payments, so it can’t be deleted.');
    }
    final photos = <String>[
      for (final e in _entries)
        if (e.loanId == id && e.photo != null) e.photo!,
      if (loan.photo != null) loan.photo!,
    ];
    await _repo.deleteLoanAndReceipts(id);
    for (final name in photos) {
      await _photos.delete(name);
    }
    _entries = await _repo.entries();
    await _reloadLoans();
  }

  Future<void> _reloadLoans() async {
    _loans = await _repo.loans();
    _recompute();
  }

  // Backup

  /// Builds the backup zip and opens the share sheet.
  Future<void> exportBackup() async {
    final file = await _backup.exportZip();
    await _backup.share(file);
  }

  /// Every entry as a CSV file, opened in the share sheet.
  Future<void> exportCsv() async {
    final csv = entriesToCsv(_entries, (e) {
      switch (e.type) {
        case EntryType.bill:
          return billById(e.billId)?.name ?? '';
        case EntryType.loanPayment:
        case EntryType.loanReceived:
          return loanById(e.loanId)?.name ?? '';
        case EntryType.income:
          return incomeById(e.incomeId)?.name ??
              debtById(e.debtId)?.name ??
              '';
        default:
          return debtById(e.debtId)?.name ?? '';
      }
    });
    await shareCsv(csv, DateTime.now());
  }

  /// Reads and validates a backup without changing anything.
  Future<BackupContents> readBackup(String path) => _backup.readBackup(path);

  /// Replaces all data with [contents], then reloads.
  Future<void> restoreBackup(BackupContents contents) async {
    try {
      await _backup.restore(contents);
    } finally {
      await load();
    }
  }
}

/// Exposes [AppState] to the widget tree.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
      : super(notifier: state);

  /// Reads the state and rebuilds [context] when it changes.
  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'No AppScope above this widget');
    return scope!.notifier!;
  }

  /// Reads the state without subscribing (for callbacks).
  static AppState read(BuildContext context) {
    final element = context.getElementForInheritedWidgetOfExactType<AppScope>();
    final scope = element?.widget as AppScope?;
    assert(scope != null, 'No AppScope above this widget');
    return scope!.notifier!;
  }
}
