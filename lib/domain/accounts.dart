/// Where the money is: a balance per account (Cash plus your saved
/// accounts) and per savings fund. All amounts are pesos, in centavos.
library;

import 'models.dart';
import 'summary.dart';

/// Key for Cash in balance maps (entries with no account).
const int cashKey = 0;

int _key(int? accountId) => accountId ?? cashKey;

/// Balance of every account from entries dated up to and including
/// [upToDate] ("yyyy-MM-dd"; null = every entry). Cash is [cashKey].
/// A transfer takes from one and adds to the other; everything else moves
/// its own account by its signed amount, so the balances always add up to
/// the app's cash.
Map<int, int> accountBalances(Iterable<Entry> entries, {String? upToDate}) {
  final out = <int, int>{cashKey: 0};
  for (final e in entries) {
    if (upToDate != null && e.date.compareTo(upToDate) > 0) continue;
    if (e.type.isTransfer) {
      final from = _key(e.accountId);
      final to = _key(e.toAccountId);
      out[from] = (out[from] ?? 0) - e.amount;
      out[to] = (out[to] ?? 0) + e.amount;
    } else {
      final k = _key(e.accountId);
      out[k] = (out[k] ?? 0) + signedAmount(e);
    }
  }
  return out;
}

/// Money in one savings fund (a savings bill).
class FundBalance {
  const FundBalance({
    this.setAside = 0,
    this.taken = 0,
    this.putBack = 0,
    this.takenToReturn = 0,
  });

  /// Every "Set aside".
  final int setAside;

  /// Every "Take from savings".
  final int taken;

  /// Every "Put back".
  final int putBack;

  /// Part of [taken] marked "I'll put it back".
  final int takenToReturn;

  /// What the fund holds now. Never below 0.
  int get balance {
    final b = setAside + putBack - taken;
    return b < 0 ? 0 : b;
  }

  /// Still to put back. Never below 0.
  int get owed {
    final o = takenToReturn - putBack;
    return o < 0 ? 0 : o;
  }

  FundBalance add(Entry e) {
    switch (e.type) {
      case EntryType.bill:
        return FundBalance(
          setAside: setAside + e.amount,
          taken: taken,
          putBack: putBack,
          takenToReturn: takenToReturn,
        );
      case EntryType.savingsTake:
        return FundBalance(
          setAside: setAside,
          taken: taken + e.amount,
          putBack: putBack,
          takenToReturn: takenToReturn + (e.owed ? e.amount : 0),
        );
      case EntryType.savingsBack:
        return FundBalance(
          setAside: setAside,
          taken: taken,
          putBack: putBack + e.amount,
          takenToReturn: takenToReturn,
        );
      default:
        return this;
    }
  }
}

/// Fund id -> its money, for every savings bill in [bills] (archived ones
/// too). Funds with nothing yet are present with zeros.
Map<int, FundBalance> fundBalances(
    Iterable<Entry> entries, Iterable<Bill> bills) {
  final ids = savingsBillIds(bills);
  final out = <int, FundBalance>{for (final id in ids) id: const FundBalance()};
  for (final e in entries) {
    final id = e.billId;
    if (id == null || !ids.contains(id)) continue;
    if (e.type != EntryType.bill && !e.type.isSavingsMove) continue;
    out[id] = out[id]!.add(e);
  }
  return out;
}

/// Dollar cents for [pesoCentavos] at [rate] (centavos per $1), rounded.
int toUsdCents(int pesoCentavos, int rate) {
  if (rate <= 0) return 0;
  return (pesoCentavos * 100 / rate).round();
}

/// Peso centavos for [usdCents] at [rate] (centavos per $1), rounded.
int toPesoCentavos(int usdCents, int rate) => (usdCents * rate / 100).round();

/// "$75.00", "−$3.50".
String formatUsd(int cents) {
  final neg = cents < 0;
  final v = cents.abs();
  final whole = (v ~/ 100).toString();
  final buf = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) buf.write(',');
    buf.write(whole[i]);
  }
  final frac = (v % 100).toString().padLeft(2, '0');
  return '${neg ? '−' : ''}\$$buf.$frac';
}

/// Default dollar rate: ₱64.00 per $1.
const int defaultUsdRate = 6400;
