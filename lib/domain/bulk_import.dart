import 'dates.dart';
import 'models.dart';
import 'receipt_match.dart';
import 'receipt_parser.dart';
import 'categories.dart';

/// One photo in "Choose photos" (several at once), before it becomes an
/// entry. Starts from what was read and holds the person's fixes.
/// What a transfer to a person was, picked on Check and save.
enum TransferKind {
  /// Bought something from them: a daily or one-time spend.
  spend,

  /// Lent them money: goes to Owed › Owed to me.
  lent,

  /// Paid back money you owed them (a loan, or an older I owe item).
  paidBack,

  /// Moved money to another account of yours.
  own,
}

class ImportDraft {
  ImportDraft({
    required this.photoPath,
    required this.guess,
    this.match,
    this.accountId,
    this.accountHint,
    this.toAccountId,
  })  : amount = guess.amount,
        date = guess.date,
        note = guess.store ?? '',
        type = match?.type ??
            (guess.isPersonTransfer ? EntryType.oneTime : EntryType.daily);

  /// The account it came from (null = Cash), and why it was picked ("Sent
  /// via BPI"), when the receipt said.
  int? accountId;
  String? accountHint;

  /// A transfer to a person asks what it was; null until picked.
  TransferKind? kind;

  /// Paid back: which loan, or which older I owe item. One of the two.
  int? paidLoanId;
  int? debtId;

  /// To my own account: where it went (null = Cash).
  int? toAccountId;

  /// Lent: when they should pay it back ("yyyy-MM-dd"), optional.
  String? dueDate;

  /// Expense category for a spend (picked from the store until changed).
  ExpenseCategory? category;
  bool categoryAuto = true;

  /// A transfer to a named person: Check and save asks what it was.
  bool get asksKind => guess.isPersonTransfer;

  /// The person on a transfer, or the note.
  String get person => guess.transfer?.recipient ?? note;

  final String photoPath;
  final ReceiptGuess guess;

  int? amount;
  DateTime? date;
  String note;
  EntryType type;

  /// The loan or bill this receipt pays, when recognised.
  final PaymentMatch? match;

  bool get _paysLoanBack => kind == TransferKind.paidBack && paidLoanId != null;

  /// What it's saved as: paying a loan back is a loan payment.
  EntryType get entryType => _paysLoanBack ? EntryType.loanPayment : type;

  /// The loan or bill to link, when it's saved as that payment.
  int? get loanId => _paysLoanBack
      ? paidLoanId
      : (type == EntryType.loanPayment ? match?.loanId : null);
  int? get billId => !_paysLoanBack && type == EntryType.bill
      ? match?.billId
      : null;

  /// Saved as one entry of its own type, the way a receipt is. Lending,
  /// paying back an older I owe item and moving money have their own steps.
  bool get isPlainEntry =>
      kind == null || kind == TransferKind.spend || _paysLoanBack;

  /// "Loan payment · GLoan", "Daily", "One-time", "Lent to Maria".
  String get typeLabel {
    if (asksKind) {
      final first = person.split(' ').first;
      switch (kind) {
        case null:
          return 'Transfer · say what it was';
        case TransferKind.lent:
          return 'Lent to $first';
        case TransferKind.paidBack:
          return 'Paid $first back';
        case TransferKind.own:
          return 'To my own account';
        case TransferKind.spend:
          break;
      }
    }
    final m = match;
    if (m != null && type == m.type) return m.label;
    return type == EntryType.oneTime ? 'One-time' : 'Daily';
  }

  /// Ticked to be added.
  bool include = false;

  /// The person changed the amount or date by hand: their word beats any
  /// "check this" hint.
  bool fixed = false;

  String? get reference => guess.reference;
}

enum ImportStatus { ready, check, needsFix, duplicate }

/// Where a draft stands and why, in words for the screen.
class ImportReview {
  const ImportReview(this.status, this.reason);

  final ImportStatus status;
  final String reason;

  /// Ready and Check go in unless unticked; the others wait for a fix.
  bool get addByDefault =>
      status == ImportStatus.ready || status == ImportStatus.check;
}

/// True when [item] (a loan or I owe item: "Maria", "Loan from Maria") is
/// about the [person] on a transfer ("Maria Santos"), by first name.
bool samePerson(String item, String person) {
  final first = person.trim().toLowerCase().split(RegExp(r'\s+')).first;
  if (first.length < 2) return false;
  return item
      .toLowerCase()
      .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
      .contains(first);
}

/// Days after which a date is worth a second look.
const int oldAfterDays = 60;

/// Reviews each of [drafts] (in order) against the others and against
/// [existing] entries:
/// - Needs a fix: no amount, no date, a date in the future, or a transfer
///   to a person not yet said what it was
/// - Possible duplicate: same reference as an earlier photo, or same amount
///   and date as an earlier photo or as an existing money-out entry
/// - Check: amount or date was guessed, or the date is over 60 days old
/// - Ready: everything else
List<ImportReview> reviewDrafts(
  List<ImportDraft> drafts,
  List<Entry> existing,
  DateTime now,
) {
  final today = DateTime(now.year, now.month, now.day);
  final out = <ImportReview>[];
  for (var i = 0; i < drafts.length; i++) {
    final d = drafts[i];
    final amount = d.amount;
    final date = d.date;
    if (amount == null || amount <= 0) {
      out.add(const ImportReview(ImportStatus.needsFix, 'Needs an amount'));
      continue;
    }
    if (date == null) {
      out.add(const ImportReview(ImportStatus.needsFix, 'Needs a date'));
      continue;
    }
    final day = DateTime(date.year, date.month, date.day);
    if (day.isAfter(today)) {
      out.add(const ImportReview(
          ImportStatus.needsFix, 'The date is in the future'));
      continue;
    }
    if (d.asksKind && d.kind == null) {
      out.add(const ImportReview(
          ImportStatus.needsFix, 'Say what this transfer was'));
      continue;
    }
    if (d.kind == TransferKind.paidBack &&
        d.debtId == null &&
        d.paidLoanId == null) {
      out.add(const ImportReview(
          ImportStatus.needsFix, 'Pick who you paid back'));
      continue;
    }
    if (d.kind == TransferKind.own && d.toAccountId == d.accountId) {
      out.add(const ImportReview(
          ImportStatus.needsFix, 'Pick a different account to move it to'));
      continue;
    }

    String? dup;
    for (var j = 0; j < i && dup == null; j++) {
      final o = drafts[j];
      if (d.reference != null && d.reference == o.reference) {
        dup = 'Same receipt as photo ${j + 1}';
      } else if (o.amount == amount &&
          o.date != null &&
          sameDay(o.date!, day)) {
        dup = 'Same amount and date as photo ${j + 1}';
      }
    }
    if (dup == null) {
      final key = dateKey(day);
      for (final e in existing) {
        if (!e.type.isMoneyIn && e.amount == amount && e.date == key) {
          dup = 'Same as an entry on ${shortDayLabel(day)}';
          break;
        }
      }
    }
    if (dup != null) {
      out.add(ImportReview(ImportStatus.duplicate, dup));
      continue;
    }

    if (!d.fixed) {
      if (d.guess.dateGuessed) {
        out.add(const ImportReview(
            ImportStatus.check, 'Check the date: it had no year'));
        continue;
      }
      if (d.guess.amountGuessed) {
        out.add(const ImportReview(
            ImportStatus.check, 'Check the amount: no total on the photo'));
        continue;
      }
      if (today.difference(day).inDays > oldAfterDays) {
        out.add(const ImportReview(
            ImportStatus.check, 'Check the date: over 2 months ago'));
        continue;
      }
    }
    out.add(const ImportReview(ImportStatus.ready, 'Ready'));
  }
  return out;
}

bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

const List<String> _weekdays = <String>[
  'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun',
];
const List<String> _monthNames = <String>[
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "Wed 18 Nov".
String shortDayLabel(DateTime d) =>
    '${_weekdays[d.weekday - 1]} ${d.day} ${_monthNames[d.month - 1]}';
