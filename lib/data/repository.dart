import 'package:sqflite/sqflite.dart';

import '../domain/models.dart';

/// Thin CRUD layer over SQLite. Business rules live in domain/ and state/.
class Repository {
  Repository(this._db);

  final Database _db;

  // Bills

  Future<List<Bill>> bills() async {
    final rows = await _db.query('bills', orderBy: 'name COLLATE NOCASE, id');
    return rows.map(Bill.fromMap).toList();
  }

  Future<int> insertBill(Bill bill) => _db.insert('bills', bill.toMap());

  Future<void> updateBill(Bill bill) async {
    await _db.update('bills', bill.toMap(),
        where: 'id = ?', whereArgs: <Object?>[bill.id]);
  }

  Future<void> deleteBill(int id) async {
    await _db.delete('bills', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  Future<bool> billHasEntries(int id) async {
    final rows = await _db.query('entries',
        columns: <String>['id'],
        where: 'bill_id = ?',
        whereArgs: <Object?>[id],
        limit: 1);
    return rows.isNotEmpty;
  }

  // Payment accounts (QR codes)

  Future<List<PayAccount>> accounts() async {
    final rows = await _db.query('accounts', orderBy: 'name COLLATE NOCASE');
    return rows.map(PayAccount.fromMap).toList();
  }

  Future<int> insertAccount(PayAccount account) =>
      _db.insert('accounts', account.toMap());

  Future<void> updateAccount(PayAccount account) async {
    await _db.update('accounts', account.toMap(),
        where: 'id = ?', whereArgs: <Object?>[account.id]);
  }

  Future<void> deleteAccount(int id) async {
    await _db.delete('accounts', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  // Settings that belong to your data (backed up with it)

  Future<Map<String, String>> settings() async {
    final rows = await _db.query('settings');
    return <String, String>{
      for (final r in rows) r['key']! as String: r['value']! as String,
    };
  }

  Future<void> setSetting(String key, String? value) async {
    if (value == null) {
      await _db.delete('settings', where: 'key = ?', whereArgs: <Object?>[key]);
    } else {
      await _db.insert('settings', <String, Object?>{'key': key, 'value': value},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  // Owed: people and jobs

  Future<List<Debt>> debts() async {
    final rows = await _db.query('debts', orderBy: 'created DESC, id DESC');
    return rows.map(Debt.fromMap).toList();
  }

  /// Adds [debt] and, when given, the entry that moved its money (money
  /// lent or borrowed), in one transaction. Returns the debt's id.
  Future<int> insertDebtWithEntry(Debt debt, {Entry? opening}) async {
    return _db.transaction((Transaction txn) async {
      final id = await txn.insert('debts', debt.toMap());
      if (opening != null) {
        await txn.insert('entries', opening.copyWith(debtId: id).toMap());
      }
      return id;
    });
  }

  Future<void> updateDebt(Debt debt) async {
    await _db.update('debts', debt.toMap(),
        where: 'id = ?', whereArgs: <Object?>[debt.id]);
  }

  /// Deletes the debt and every entry linked to it.
  Future<void> deleteDebtAndEntries(int id) async {
    await _db.transaction((Transaction txn) async {
      await txn.delete('entries',
          where: 'debt_id = ?', whereArgs: <Object?>[id]);
      await txn.delete('debts', where: 'id = ?', whereArgs: <Object?>[id]);
    });
  }

  // Monthly income sources

  /// Ordered by the day they arrive.
  Future<List<IncomeSource>> incomes() async {
    final rows = await _db.query('incomes', orderBy: 'day, name COLLATE NOCASE');
    return rows.map(IncomeSource.fromMap).toList();
  }

  Future<int> insertIncome(IncomeSource source) =>
      _db.insert('incomes', source.toMap());

  Future<void> updateIncome(IncomeSource source) async {
    await _db.update('incomes', source.toMap(),
        where: 'id = ?', whereArgs: <Object?>[source.id]);
  }

  Future<void> deleteIncome(int id) async {
    await _db.delete('incomes', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  Future<bool> incomeHasEntries(int id) async {
    final rows = await _db.query('entries',
        columns: <String>['id'],
        where: 'income_id = ?',
        whereArgs: <Object?>[id],
        limit: 1);
    return rows.isNotEmpty;
  }

  // Loans

  Future<List<Loan>> loans() async {
    final rows = await _db.query('loans', orderBy: 'created, id');
    return rows.map(Loan.fromMap).toList();
  }

  Future<void> updateLoan(Loan loan) async {
    await _db.update('loans', loan.toMap(),
        where: 'id = ?', whereArgs: <Object?>[loan.id]);
  }

  /// Adds [loan] and, when [received] is given, the "loan received" entry
  /// for it, in one transaction. Returns the new loan id.
  Future<int> insertLoanWithReceipt(Loan loan, {Entry? received}) {
    return _db.transaction<int>((Transaction txn) async {
      final id = await txn.insert('loans', loan.toMap());
      if (received != null) {
        final map = received.toMap();
        map['loan_id'] = id;
        await txn.insert('entries', map);
      }
      return id;
    });
  }

  /// True when the loan has at least one payment (not counting the money
  /// received when it was added).
  Future<bool> loanHasPayments(int id) async {
    final rows = await _db.query('entries',
        columns: <String>['id'],
        where: 'loan_id = ? AND type = ?',
        whereArgs: <Object?>[id, EntryType.loanPayment.dbValue],
        limit: 1);
    return rows.isNotEmpty;
  }

  /// Deletes the loan and its "loan received" entries in one transaction.
  Future<void> deleteLoanAndReceipts(int id) async {
    await _db.transaction((Transaction txn) async {
      await txn.delete('entries',
          where: 'loan_id = ? AND type = ?',
          whereArgs: <Object?>[id, EntryType.loanReceived.dbValue]);
      await txn.delete('loans', where: 'id = ?', whereArgs: <Object?>[id]);
    });
  }

  // Entries

  /// All entries, newest first.
  Future<List<Entry>> entries() async {
    final rows = await _db.query('entries', orderBy: 'date DESC, id DESC');
    return rows.map(Entry.fromMap).toList();
  }

  Future<int> insertEntry(Entry entry) => _db.insert('entries', entry.toMap());

  Future<void> updateEntry(Entry entry) async {
    await _db.update('entries', entry.toMap(),
        where: 'id = ?', whereArgs: <Object?>[entry.id]);
  }

  Future<void> deleteEntry(int id) async {
    await _db.delete('entries', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  // Backup

  /// Replaces every row with the given ones, keeping their ids, inside one
  /// transaction. If anything throws, the transaction rolls back and the
  /// existing data is untouched.
  Future<void> replaceAll({
    required List<Bill> bills,
    required List<Loan> loans,
    required List<IncomeSource> incomes,
    required List<PayAccount> accounts,
    required List<Entry> entries,
    List<Debt> debts = const <Debt>[],
    Map<String, String>? settings,
  }) async {
    await _db.transaction((Transaction txn) async {
      await txn.delete('entries');
      await txn.delete('debts');
      if (settings != null) {
        await txn.delete('settings');
        for (final e in settings.entries) {
          await txn.insert('settings',
              <String, Object?>{'key': e.key, 'value': e.value});
        }
      }
      await txn.delete('bills');
      await txn.delete('loans');
      await txn.delete('incomes');
      await txn.delete('accounts');
      for (final a in accounts) {
        await txn.insert('accounts', a.toMap());
      }
      for (final b in bills) {
        await txn.insert('bills', b.toMap());
      }
      for (final i in incomes) {
        await txn.insert('incomes', i.toMap());
      }
      for (final l in loans) {
        await txn.insert('loans', l.toMap());
      }
      for (final d in debts) {
        await txn.insert('debts', d.toMap());
      }
      for (final e in entries) {
        await txn.insert('entries', e.toMap());
      }
    });
  }
}
