/// Owed: what each person or job still owes you, or you still owe them.
library;

import 'models.dart';

/// True when [e] pays toward its debt (collecting, paying back, a job's
/// income, a pay-later purchase), as opposed to the entry that started it
/// (money lent or borrowed).
bool paysTowardDebt(Entry e) =>
    e.debtId != null &&
    (e.type == EntryType.collected ||
        e.type == EntryType.repaid ||
        e.type == EntryType.income ||
        e.type == EntryType.oneTime ||
        e.type == EntryType.daily ||
        e.type == EntryType.bill);

/// Debt id -> everything paid toward it so far.
Map<int, int> debtPaidTotals(Iterable<Entry> entries) {
  final out = <int, int>{};
  for (final e in entries) {
    if (!paysTowardDebt(e)) continue;
    out[e.debtId!] = (out[e.debtId!] ?? 0) + e.amount;
  }
  return out;
}

/// What is left on [debt]. Never below 0.
int debtRemaining(Debt debt, Map<int, int> paid) {
  final done = debt.id == null ? 0 : (paid[debt.id] ?? 0);
  final left = debt.amount - done;
  return left < 0 ? 0 : left;
}

/// Everything you still owe people (not loans).
int iOweTotal(Iterable<Debt> debts, Map<int, int> paid) {
  var total = 0;
  for (final d in debts) {
    if (!d.kind.toMe) total += debtRemaining(d, paid);
  }
  return total;
}

/// Everything still owed to you.
int owedToMeTotal(Iterable<Debt> debts, Map<int, int> paid) {
  var total = 0;
  for (final d in debts) {
    if (d.kind.toMe) total += debtRemaining(d, paid);
  }
  return total;
}

/// The entry type for a payment on [debt]: collecting lent money isn't
/// income, a job's payment is; paying back a loan from a person isn't
/// spending, paying for something bought on credit is.
EntryType paymentTypeFor(Debt debt) {
  switch (debt.kind) {
    case DebtKind.lent:
      return EntryType.collected;
    case DebtKind.job:
      return EntryType.income;
    case DebtKind.borrowed:
      return EntryType.repaid;
    case DebtKind.later:
      return EntryType.oneTime;
  }
}

/// The entry that moves money when [debt] starts, if any: lending takes it
/// out of your account, borrowing puts it in.
EntryType? openingTypeFor(Debt debt) {
  switch (debt.kind) {
    case DebtKind.lent:
      return EntryType.lent;
    case DebtKind.borrowed:
      return EntryType.borrowed;
    case DebtKind.job:
    case DebtKind.later:
      return null;
  }
}
