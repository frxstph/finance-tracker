/// Splitting loans into ones still being paid and ones paid off.
library;

import 'models.dart';
import 'summary.dart';

/// A loan with nothing left to pay.
class PaidOffLoan {
  const PaidOffLoan({
    required this.loan,
    required this.paid,
    required this.finishedMonth,
  });

  final Loan loan;

  /// Everything paid on it, in centavos.
  final int paid;

  /// "yyyy-MM" of its last payment, or null when it has none (a loan of
  /// ₱0).
  final String? finishedMonth;
}

/// Loans still being paid, in their usual order, and paid-off loans, the
/// most recently finished first.
class LoanSplit {
  const LoanSplit({required this.open, required this.paidOff});

  final List<Loan> open;
  final List<PaidOffLoan> paidOff;

  /// Total paid on every paid-off loan.
  int get paidOffTotal =>
      paidOff.fold<int>(0, (sum, p) => sum + p.paid);
}

LoanSplit splitPaidOff(List<Loan> loans, Iterable<Entry> entries) {
  final totals = loanPaymentTotals(entries);
  final lastPaid = <int, String>{};
  for (final e in entries) {
    if (e.type != EntryType.loanPayment || e.loanId == null) continue;
    if (e.date.length < 7) continue;
    final m = e.date.substring(0, 7);
    final prev = lastPaid[e.loanId!];
    if (prev == null || m.compareTo(prev) > 0) lastPaid[e.loanId!] = m;
  }

  final open = <Loan>[];
  final paidOff = <PaidOffLoan>[];
  for (final l in loans) {
    if (loanBalance(l, totals) > 0) {
      open.add(l);
    } else {
      paidOff.add(PaidOffLoan(
        loan: l,
        paid: l.id == null ? 0 : (totals[l.id] ?? 0),
        finishedMonth: l.id == null ? null : lastPaid[l.id],
      ));
    }
  }
  paidOff.sort((a, b) {
    final am = a.finishedMonth ?? '';
    final bm = b.finishedMonth ?? '';
    final byMonth = bm.compareTo(am);
    return byMonth != 0 ? byMonth : a.loan.name.compareTo(b.loan.name);
  });
  return LoanSplit(open: open, paidOff: paidOff);
}
