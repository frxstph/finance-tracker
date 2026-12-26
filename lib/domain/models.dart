/// Plain data classes for the finance tracker. No Flutter or sqflite imports.
library;

enum EntryType {
  income('income', 'Income'),
  bill('bill', 'Bill'),
  oneTime('one_time', 'One-time'),
  daily('daily', 'Daily'),
  loanPayment('loan_payment', 'Loan payment'),

  /// Money received from a new loan. Raises cash but is not income.
  /// Created when a loan is added; never picked by hand.
  loanReceived('loan_received', 'Loan received'),

  /// A correction that adds to cash (a starting balance, found money, a
  /// cash count that came out higher). Not income.
  adjustIn('adjust_in', 'Adjustment'),

  /// A correction that takes from cash (a cash count that came out lower).
  /// Not spending.
  adjustOut('adjust_out', 'Adjustment'),

  /// Money moved from one account to another (`account_id` to
  /// `to_account_id`). Neither money in nor out.
  transfer('transfer', 'Transfer'),

  /// Money taken out of a savings fund (`bill_id`) into an account. Raises
  /// cash but is not income. `owed` marks money to put back.
  savingsTake('savings_take', 'From savings'),

  /// Money put back into a savings fund (`bill_id`) from an account. Lowers
  /// cash but is not spending.
  savingsBack('savings_back', 'Put back to savings'),

  /// Money lent to someone (`debt_id`). Leaves an account; not spending.
  lent('lent', 'Lent'),

  /// Lent money coming back (`debt_id`). Not income.
  collected('collected', 'Collected'),

  /// Money borrowed from someone (`debt_id`). Comes in; not income.
  borrowed('borrowed', 'Borrowed'),

  /// Paying someone back (`debt_id`). Goes out; not spending.
  repaid('repaid', 'Paid back');

  const EntryType(this.dbValue, this.label);

  /// Value stored in the `entries.type` column and in backups.
  final String dbValue;

  /// Sentence-case label for the UI.
  final String label;

  static EntryType fromDb(String value) {
    for (final t in EntryType.values) {
      if (t.dbValue == value) return t;
    }
    throw FormatException('Unknown entry type: $value');
  }

  /// Money coming in (shown green with a plus sign).
  bool get isMoneyIn =>
      this == income ||
      this == loanReceived ||
      this == adjustIn ||
      this == savingsTake ||
      this == collected ||
      this == borrowed;

  /// Moves money between accounts: changes no totals.
  bool get isTransfer => this == transfer;

  /// Taking from or putting back into a savings fund.
  bool get isSavingsMove => this == savingsTake || this == savingsBack;

  /// Lending, borrowing and paying those back: linked to a debt through
  /// `debt_id`. Neither income nor spending.
  bool get isDebtMove =>
      this == lent || this == collected || this == borrowed || this == repaid;

  /// Linked to a bill (or savings fund) through `bill_id`.
  bool get needsBill => this == bill || isSavingsMove;

  bool get isAdjustment => this == adjustIn || this == adjustOut;

  /// Linked to a loan through `loan_id`.
  bool get needsLoan => this == loanPayment || this == loanReceived;

  /// Offered in the quick add type chips.
  /// "Adjustment" shows as one chip (adjustIn) with an add/take toggle.
  /// Transfers and savings moves have screens of their own.
  bool get userSelectable =>
      this != loanReceived &&
      this != adjustOut &&
      !isTransfer &&
      !isSavingsMove &&
      !isDebtMove;
}

/// How a loan is paid back.
enum LoanPlan {
  /// One payment of the whole amount, due in the loan's start month.
  full('full', 'One-time'),

  /// Equal payments over a number of months, from the start month.
  monthly('monthly', 'Installment');

  const LoanPlan(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static LoanPlan fromDb(String value) {
    for (final p in LoanPlan.values) {
      if (p.dbValue == value) return p;
    }
    throw FormatException('Unknown loan plan: $value');
  }
}

int _int(Object? v, String field) {
  if (v is int) return v;
  if (v is num && v == v.roundToDouble()) return v.toInt();
  throw FormatException('Field "$field" must be a whole number');
}

int? _intOrNull(Object? v, String field) => v == null ? null : _int(v, field);

String _str(Object? v, String field) {
  if (v is String) return v;
  throw FormatException('Field "$field" must be text');
}

/// How often a bill comes around.
enum BillFrequency {
  monthly('monthly', 'Monthly', 'a month'),
  weekly('weekly', 'Weekly', 'a week'),
  daily('daily', 'Daily', 'a day'),
  once('once', 'One time', 'once');

  const BillFrequency(this.dbValue, this.label, this.per);

  final String dbValue;
  final String label;

  /// "₱500 a week", "₱3,000 once".
  final String per;

  static BillFrequency fromDb(String value) {
    for (final f in BillFrequency.values) {
      if (f.dbValue == value) return f;
    }
    throw FormatException('Unknown bill frequency: $value');
  }
}

class Bill {
  const Bill({
    this.id,
    required this.name,
    required this.amount,
    this.active = true,
    this.frequency = BillFrequency.monthly,
    this.times,
    this.startDate,
    this.savings = false,
    this.keptIn = '',
  });

  final int? id;
  final String name;

  /// For savings: where the money physically is ("GoTyme", "a jar at
  /// home"). Just a label; empty when not set.
  final String keptIn;

  /// True for money set aside on a schedule (an emergency fund, a baby
  /// fund). Works like a bill: it is due, it leaves cash when set aside and
  /// Safe to spend keeps it aside. It shows in its own Savings section and
  /// is not counted as spending.
  final bool savings;

  /// Amount each time it is due, in centavos.
  final int amount;

  /// False when archived.
  final bool active;

  final BillFrequency frequency;

  /// How many times it is paid in all, or null for no end. Not used for
  /// [BillFrequency.once].
  final int? times;

  /// "yyyy-MM-dd": the first time it is due (the due date for a one-time
  /// bill). Null only for monthly bills made before schedules existed: those
  /// are due every month.
  final String? startDate;

  Bill copyWith({
    int? id,
    String? name,
    int? amount,
    bool? active,
    BillFrequency? frequency,
    int? times,
    bool clearTimes = false,
    String? startDate,
    bool clearStartDate = false,
    bool? savings,
    String? keptIn,
  }) {
    return Bill(
      id: id ?? this.id,
      name: name ?? this.name,
      amount: amount ?? this.amount,
      active: active ?? this.active,
      frequency: frequency ?? this.frequency,
      times: clearTimes ? null : (times ?? this.times),
      startDate: clearStartDate ? null : (startDate ?? this.startDate),
      savings: savings ?? this.savings,
      keptIn: keptIn ?? this.keptIn,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      if (id != null) 'id': id,
      'name': name,
      'amount': amount,
      'active': active ? 1 : 0,
      'frequency': frequency.dbValue,
      'times': times,
      'start_date': startDate,
      'savings': savings ? 1 : 0,
      'kept_in': keptIn,
    };
  }

  /// Rows from before schedules existed read as monthly, no end, no start.
  /// Rows from before savings existed read as bills.
  factory Bill.fromMap(Map<String, Object?> map) {
    final freq = map['frequency'];
    final start = map['start_date'];
    return Bill(
      id: _intOrNull(map['id'], 'id'),
      name: _str(map['name'], 'name'),
      amount: _int(map['amount'], 'amount'),
      active: _int(map['active'] ?? 1, 'active') != 0,
      frequency: freq == null
          ? BillFrequency.monthly
          : BillFrequency.fromDb(_str(freq, 'frequency')),
      times: _intOrNull(map['times'], 'times'),
      startDate: start == null ? null : _str(start, 'start_date'),
      savings: _int(map['savings'] ?? 0, 'savings') != 0,
      keptIn: map['kept_in'] == null ? '' : _str(map['kept_in'], 'kept_in'),
    );
  }
}

class Loan {
  const Loan({
    this.id,
    required this.name,
    required this.principal,
    required this.created,
    this.plan = LoanPlan.full,
    this.months = 1,
    required this.startMonth,
    this.photo,
    this.dueDay,
    this.gotItem = false,
    this.category,
  });

  final int? id;
  final String name;

  /// Total owed when added, in centavos.
  final int principal;

  /// yyyy-MM-dd: the day the loan started (for an item, the day you got it).
  final String created;

  /// You got an item for it, not money (a phone on installment). The Income
  /// statement counts [principal] as an expense on [created]. No money moves
  /// that day, so there is no entry and the cash flow is left alone.
  final bool gotItem;

  /// For [gotItem]: its expense category (`ExpenseCategory.dbValue`), or null
  /// when not picked (the statement then guesses from the name).
  final String? category;

  final LoanPlan plan;

  /// Number of monthly payments. Always 1 for [LoanPlan.full].
  final int months;

  /// "yyyy-MM": the due month for a full payment, or the first month of a
  /// monthly plan.
  final String startMonth;

  /// File name of a photo of the loan (agreement, IOU) in the receipts
  /// folder, or null.
  final String? photo;

  bool get hasPhoto => photo != null && photo!.isNotEmpty;

  /// Day of the month payments are due (1–31; 29–31 fall on the last day of
  /// shorter months), or null for "any day".
  final int? dueDay;

  /// Number of payments the plan has.
  int get paymentCount => plan == LoanPlan.full || months < 1 ? 1 : months;

  /// Amount due each month, rounded up to the centavo so the payments cover
  /// the total. The last payment is whatever is left.
  int get installment {
    final n = paymentCount;
    return (principal + n - 1) ~/ n;
  }

  Loan copyWith({
    int? id,
    String? name,
    int? principal,
    String? created,
    LoanPlan? plan,
    int? months,
    String? startMonth,
    String? photo,
    bool clearPhoto = false,
    int? dueDay,
    bool clearDueDay = false,
    bool? gotItem,
    String? category,
    bool clearCategory = false,
  }) {
    return Loan(
      id: id ?? this.id,
      name: name ?? this.name,
      principal: principal ?? this.principal,
      created: created ?? this.created,
      plan: plan ?? this.plan,
      months: months ?? this.months,
      startMonth: startMonth ?? this.startMonth,
      photo: clearPhoto ? null : (photo ?? this.photo),
      dueDay: clearDueDay ? null : (dueDay ?? this.dueDay),
      gotItem: gotItem ?? this.gotItem,
      category: clearCategory ? null : (category ?? this.category),
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      if (id != null) 'id': id,
      'name': name,
      'principal': principal,
      'created': created,
      'plan': plan.dbValue,
      'months': paymentCount,
      'start_month': startMonth,
      'photo': photo,
      'due_day': dueDay,
      'got_item': gotItem ? 1 : 0,
      'category': category,
    };
  }

  /// Rows from before repayment plans existed have no plan columns: they
  /// read as "pay in full", due in the month the loan was added.
  factory Loan.fromMap(Map<String, Object?> map) {
    final created = _str(map['created'], 'created');
    final rawPlan = map['plan'];
    final rawStart = map['start_month'];
    final rawPhoto = map['photo'];
    return Loan(
      id: _intOrNull(map['id'], 'id'),
      name: _str(map['name'], 'name'),
      principal: _int(map['principal'], 'principal'),
      created: created,
      plan: rawPlan == null
          ? LoanPlan.full
          : LoanPlan.fromDb(_str(rawPlan, 'plan')),
      months: map['months'] == null ? 1 : _int(map['months'], 'months'),
      startMonth: rawStart == null
          ? (created.length >= 7 ? created.substring(0, 7) : created)
          : _str(rawStart, 'start_month'),
      photo: rawPhoto == null ? null : _str(rawPhoto, 'photo'),
      dueDay: _intOrNull(map['due_day'], 'due_day'),
      gotItem: _int(map['got_item'] ?? 0, 'got_item') != 0,
      category: map['category'] is String && (map['category'] as String).isNotEmpty
          ? map['category'] as String
          : null,
    );
  }
}

/// Money that comes in every month on a set day (salary on the 19th, an
/// allowance on the 1st). Each month it is expected until an income entry
/// linked to it is recorded in that month.
class IncomeSource {
  const IncomeSource({
    this.id,
    required this.name,
    required this.amount,
    required this.day,
    this.active = true,
  });

  final int? id;
  final String name;

  /// Expected amount each month, in centavos.
  final int amount;

  /// Day of the month it usually arrives, 1–31. In a shorter month it
  /// arrives on the last day.
  final int day;

  /// False = archived: no longer expected.
  final bool active;

  IncomeSource copyWith({
    int? id,
    String? name,
    int? amount,
    int? day,
    bool? active,
  }) {
    return IncomeSource(
      id: id ?? this.id,
      name: name ?? this.name,
      amount: amount ?? this.amount,
      day: day ?? this.day,
      active: active ?? this.active,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      if (id != null) 'id': id,
      'name': name,
      'amount': amount,
      'day': day,
      'active': active ? 1 : 0,
    };
  }

  factory IncomeSource.fromMap(Map<String, Object?> map) {
    return IncomeSource(
      id: _intOrNull(map['id'], 'id'),
      name: _str(map['name'], 'name'),
      amount: _int(map['amount'], 'amount'),
      day: _int(map['day'], 'day'),
      active: _int(map['active'], 'active') != 0,
    );
  }
}

/// A place people send you money: a bank or e-wallet account with its QR
/// code (a screenshot or photo kept in the receipts folder).
class PayAccount {
  const PayAccount({
    this.id,
    required this.name,
    this.details = '',
    this.photo,
    this.usd = false,
  });

  final int? id;

  /// "GCash", "BPI savings".
  final String name;

  /// Kept in US dollars (Wise). Amounts are still stored in pesos; the
  /// dollar rate converts them for typing in and showing.
  final bool usd;

  /// Free text: account name, number, notes.
  final String details;

  /// File name of the QR image, or null.
  final String? photo;

  PayAccount copyWith({
    int? id,
    String? name,
    String? details,
    String? photo,
    bool clearPhoto = false,
    bool? usd,
  }) {
    return PayAccount(
      id: id ?? this.id,
      name: name ?? this.name,
      details: details ?? this.details,
      photo: clearPhoto ? null : (photo ?? this.photo),
      usd: usd ?? this.usd,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      if (id != null) 'id': id,
      'name': name,
      'details': details,
      'photo': photo,
      'usd': usd ? 1 : 0,
    };
  }

  /// Rows from before balances existed read as peso accounts.
  factory PayAccount.fromMap(Map<String, Object?> map) {
    final rawPhoto = map['photo'];
    return PayAccount(
      id: _intOrNull(map['id'], 'id'),
      name: _str(map['name'], 'name'),
      details: map['details'] == null ? '' : _str(map['details'], 'details'),
      photo: rawPhoto == null ? null : _str(rawPhoto, 'photo'),
      usd: _int(map['usd'] ?? 0, 'usd') != 0,
    );
  }
}

/// What kind of debt: two you are owed, two you owe.
enum DebtKind {
  /// You lent money. Getting it back isn't income.
  lent('lent', 'Lent money'),

  /// A job or sale you're waiting to be paid for. Counts as income when
  /// collected.
  job('job', 'Waiting for payment'),

  /// You borrowed money from someone. Paying it back isn't spending.
  borrowed('borrowed', 'Borrowed'),

  /// Something you bought or used and will pay later. Paying it is
  /// spending.
  later('later', 'Pay later');

  const DebtKind(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static DebtKind fromDb(String value) {
    for (final k in DebtKind.values) {
      if (k.dbValue == value) return k;
    }
    throw FormatException('Unknown debt kind: $value');
  }

  /// Someone owes you (Owed to me) rather than you owing them.
  bool get toMe => this == lent || this == job;

  /// Money moved when it started (you handed it over or received it).
  bool get movedMoney => this == lent || this == borrowed;
}

/// A person or job in Owed: money owed to you, or a small debt you owe.
/// (Loans stay in their own table.)
class Debt {
  const Debt({
    this.id,
    required this.name,
    required this.kind,
    required this.amount,
    required this.created,
    this.dueDate,
    this.note = '',
  });

  final int? id;

  /// "Mark", "Logo design job".
  final String name;
  final DebtKind kind;

  /// The whole amount, in centavos.
  final int amount;

  /// yyyy-MM-dd it started.
  final String created;

  /// yyyy-MM-dd to pay back by, or null.
  final String? dueDate;
  final String note;

  Debt copyWith({
    int? id,
    String? name,
    DebtKind? kind,
    int? amount,
    String? created,
    String? dueDate,
    bool clearDueDate = false,
    String? note,
  }) {
    return Debt(
      id: id ?? this.id,
      name: name ?? this.name,
      kind: kind ?? this.kind,
      amount: amount ?? this.amount,
      created: created ?? this.created,
      dueDate: clearDueDate ? null : (dueDate ?? this.dueDate),
      note: note ?? this.note,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      if (id != null) 'id': id,
      'name': name,
      'kind': kind.dbValue,
      'amount': amount,
      'created': created,
      'due_date': dueDate,
      'note': note,
    };
  }

  factory Debt.fromMap(Map<String, Object?> map) {
    final due = map['due_date'];
    return Debt(
      id: _intOrNull(map['id'], 'id'),
      name: _str(map['name'], 'name'),
      kind: DebtKind.fromDb(_str(map['kind'], 'kind')),
      amount: _int(map['amount'], 'amount'),
      created: _str(map['created'], 'created'),
      dueDate: due == null ? null : _str(due, 'due_date'),
      note: map['note'] == null ? '' : _str(map['note'], 'note'),
    );
  }
}

/// "1st", "2nd", "3rd", "19th", "21st".
String ordinalDay(int day) {
  final mod100 = day % 100;
  if (mod100 >= 11 && mod100 <= 13) return '${day}th';
  switch (day % 10) {
    case 1:
      return '${day}st';
    case 2:
      return '${day}nd';
    case 3:
      return '${day}rd';
    default:
      return '${day}th';
  }
}

class Entry {
  const Entry({
    this.id,
    required this.type,
    required this.amount,
    this.note = '',
    required this.date,
    this.billId,
    this.loanId,
    this.incomeId,
    this.photo,
    required this.createdAt,
    this.accountId,
    this.toAccountId,
    this.usdAmount,
    this.owed = false,
    this.debtId,
    this.category,
  });

  final int? id;
  final EntryType type;

  /// The debt (Owed) this entry belongs to, or null.
  final int? debtId;

  /// Expense category (`ExpenseCategory.dbValue`) for spending and bills,
  /// or null when not picked (the statements then guess from the note).
  final String? category;

  /// The account the money came from or went into; null means Cash.
  final int? accountId;

  /// For a transfer: the account it went into; null means Cash.
  final int? toAccountId;

  /// The dollar amount typed, in cents, when it was typed in dollars.
  /// [amount] is always the peso value.
  final int? usdAmount;

  /// For [EntryType.savingsTake]: to be put back.
  final bool owed;

  /// Always positive, in centavos.
  final int amount;
  final String note;

  /// yyyy-MM-dd
  final String date;

  /// Set only when [type] is [EntryType.bill].
  final int? billId;

  /// Set only when [type] needs a loan ([EntryType.needsLoan]).
  final int? loanId;

  /// The monthly income source this income came from, or null. Only for
  /// [EntryType.income].
  final int? incomeId;

  /// File name inside the receipts folder, or null.
  final String? photo;

  /// ISO timestamp.
  final String createdAt;

  bool get hasPhoto => photo != null && photo!.isNotEmpty;

  Entry copyWith({
    int? id,
    EntryType? type,
    int? amount,
    String? note,
    String? date,
    int? billId,
    int? loanId,
    int? incomeId,
    String? photo,
    bool clearPhoto = false,
    String? createdAt,
    int? accountId,
    bool clearAccount = false,
    int? toAccountId,
    bool clearToAccount = false,
    int? usdAmount,
    bool clearUsd = false,
    bool? owed,
    int? debtId,
    String? category,
    bool clearCategory = false,
  }) {
    return Entry(
      id: id ?? this.id,
      type: type ?? this.type,
      amount: amount ?? this.amount,
      note: note ?? this.note,
      date: date ?? this.date,
      billId: billId ?? this.billId,
      loanId: loanId ?? this.loanId,
      incomeId: incomeId ?? this.incomeId,
      photo: clearPhoto ? null : (photo ?? this.photo),
      createdAt: createdAt ?? this.createdAt,
      accountId: clearAccount ? null : (accountId ?? this.accountId),
      toAccountId: clearToAccount ? null : (toAccountId ?? this.toAccountId),
      usdAmount: clearUsd ? null : (usdAmount ?? this.usdAmount),
      owed: owed ?? this.owed,
      debtId: debtId ?? this.debtId,
      category: clearCategory ? null : (category ?? this.category),
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      if (id != null) 'id': id,
      'type': type.dbValue,
      'amount': amount,
      'note': note,
      'date': date,
      'bill_id': billId,
      'loan_id': loanId,
      'income_id': incomeId,
      'photo': photo,
      'created_at': createdAt,
      'account_id': accountId,
      'to_account_id': toAccountId,
      'usd_amount': usdAmount,
      'owed': owed ? 1 : 0,
      'debt_id': debtId,
      'category': category,
    };
  }

  factory Entry.fromMap(Map<String, Object?> map) {
    final photo = map['photo'];
    return Entry(
      id: _intOrNull(map['id'], 'id'),
      type: EntryType.fromDb(_str(map['type'], 'type')),
      amount: _int(map['amount'], 'amount'),
      note: map['note'] == null ? '' : _str(map['note'], 'note'),
      date: _str(map['date'], 'date'),
      billId: _intOrNull(map['bill_id'], 'bill_id'),
      loanId: _intOrNull(map['loan_id'], 'loan_id'),
      incomeId: _intOrNull(map['income_id'], 'income_id'),
      photo: photo == null ? null : _str(photo, 'photo'),
      createdAt: _str(map['created_at'], 'created_at'),
      accountId: _intOrNull(map['account_id'], 'account_id'),
      toAccountId: _intOrNull(map['to_account_id'], 'to_account_id'),
      usdAmount: _intOrNull(map['usd_amount'], 'usd_amount'),
      owed: _int(map['owed'] ?? 0, 'owed') != 0,
      debtId: _intOrNull(map['debt_id'], 'debt_id'),
      category: map['category'] is String && (map['category'] as String).isNotEmpty
          ? map['category'] as String
          : null,
    );
  }
}
