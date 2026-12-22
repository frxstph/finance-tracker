import 'package:finance_tracker/domain/models.dart';
import 'package:finance_tracker/state/books_controller.dart';
import 'package:finance_tracker/domain/recent.dart';
import 'package:finance_tracker/domain/reminders.dart';
import 'package:flutter_test/flutter_test.dart';

Entry _e(
  EntryType type,
  int amount,
  String date, {
  String note = '',
  int? accountId,
  int? incomeId,
  String created = '2026-12-01T10:00:00',
}) =>
    Entry(
      type: type,
      amount: amount,
      note: note,
      date: date,
      accountId: accountId,
      incomeId: incomeId,
      createdAt: created,
    );

void main() {
  group('recentSpends', () {
    test('one per note, newest first, at most three', () {
      final list = recentSpends(<Entry>[
        _e(EntryType.daily, 28900, '2026-12-20', note: 'Jollibee', accountId: 2),
        _e(EntryType.daily, 17600, '2026-12-21', note: 'Grab'),
        _e(EntryType.daily, 25000, '2026-12-18', note: 'jollibee'),
        _e(EntryType.oneTime, 9500, '2026-12-19', note: '7-Eleven'),
        _e(EntryType.daily, 5000, '2026-12-17', note: 'Bakery'),
        _e(EntryType.bill, 99900, '2026-12-22', note: 'Meralco'),
        _e(EntryType.daily, 1000, '2026-12-22'),
      ]);
      expect(list.map((r) => r.note), <String>['Grab', 'Jollibee', '7-Eleven']);
      expect(list[1].amount, 28900);
      expect(list[1].accountId, 2);
      expect(list[2].type, EntryType.oneTime);
    });

    test('same day: the one added later wins', () {
      final list = recentSpends(<Entry>[
        _e(EntryType.daily, 100, '2026-12-20',
            note: 'Coffee', created: '2026-12-20T08:00:00'),
        _e(EntryType.daily, 200, '2026-12-20',
            note: 'coffee', created: '2026-12-20T15:00:00'),
      ]);
      expect(list.single.amount, 200);
    });
  });

  group('usualAccount', () {
    final entries = <Entry>[
      _e(EntryType.daily, 100, '2026-12-10', accountId: 1),
      _e(EntryType.daily, 100, '2026-12-12', accountId: 2),
      _e(EntryType.income, 100, '2026-12-15', accountId: 3),
    ];
    test('newest entry of that type', () {
      expect(usualAccount(entries, EntryType.daily, <int>{1, 2, 3}), 2);
      expect(usualAccount(entries, EntryType.income, <int>{1, 2, 3}), 3);
    });
    test('deleted account or nothing to go on means Cash', () {
      expect(usualAccount(entries, EntryType.daily, <int>{1}), isNull);
      expect(usualAccount(entries, EntryType.bill, <int>{1, 2}), isNull);
    });
  });

  group('paydayReminders', () {
    const salary = IncomeSource(id: 1, name: 'Salary', amount: 3150000, day: 25);
    const allowance =
        IncomeSource(id: 2, name: 'Allowance', amount: 500000, day: 31);

    test('this month and next, at 8 am, tap opens Monthly', () {
      final r = paydayReminders(
          <IncomeSource>[salary], const <Entry>[], DateTime(2026, 12, 22, 12));
      expect(r.map((x) => x.at), <DateTime>[
        DateTime(2026, 12, 25, 8),
        DateTime(2027, 1, 25, 8),
      ]);
      expect(r.first.title, 'Salary came in?');
      expect(r.first.body, '₱31,500 is due today. Tap to mark it received.');
      expect(r.first.action, 'monthly');
      expect(r.first.id, 202612253);
    });

    test('already received this month: only next month', () {
      final r = paydayReminders(<IncomeSource>[salary], <Entry>[
        _e(EntryType.income, 3150000, '2026-12-20', incomeId: 1),
      ], DateTime(2026, 12, 22, 12));
      expect(r.single.at, DateTime(2027, 1, 25, 8));
    });

    test('day 31 in a short month lands on the last day', () {
      final r = paydayReminders(
          <IncomeSource>[allowance], const <Entry>[], DateTime(2027, 2, 1, 12));
      expect(r.first.at, DateTime(2027, 2, 28, 8));
    });

    test('same day incomes share one', () {
      const other = IncomeSource(id: 3, name: 'Sideline', amount: 100000, day: 25);
      final r = paydayReminders(<IncomeSource>[salary, other],
          const <Entry>[], DateTime(2026, 12, 22, 12));
      expect(r.first.title, 'Salary and Sideline came in?');
      expect(r.first.body, startsWith('₱32,500'));
    });

    test('archived incomes are skipped', () {
      final r = paydayReminders(<IncomeSource>[salary.copyWith(active: false)],
          const <Entry>[], DateTime(2026, 12, 22, 12));
      expect(r, isEmpty);
    });
  });

  group('checkInReminders', () {
    test('next seven evenings, skipping days with a spend', () {
      final r = checkInReminders(<Entry>[
        _e(EntryType.daily, 100, '2026-12-22'),
        _e(EntryType.bill, 100, '2026-12-23'),
      ], DateTime(2026, 12, 22, 12));
      expect(r.length, 6);
      expect(r.first.at, DateTime(2026, 12, 23, 21));
      expect(r.first.action, 'add');
      expect(r.first.button, 'Add a spend');
      expect(r.first.dismiss, 'Nothing today');
      expect(r.first.id, 202612234);
    });

    test('after the time: starts tomorrow; custom time', () {
      final r = checkInReminders(const <Entry>[], DateTime(2026, 12, 22, 22),
          minutes: 20 * 60 + 30, days: 2);
      expect(r.single.at, DateTime(2026, 12, 23, 20, 30));
    });
  });

  test('backupSlug', () {
    expect(backupSlug('Personal'), 'personal');
    expect(backupSlug('Sari-sari Store!'), 'sari-sari-store');
    expect(backupSlug('***'), 'books');
  });

  group('budgetWin', () {
    final entries = <Entry>[
      _e(EntryType.daily, 800000, '2026-11-10'),
      _e(EntryType.oneTime, 200000, '2026-11-20'),
      _e(EntryType.bill, 900000, '2026-11-05'),
      _e(EntryType.daily, 999900, '2026-12-01'),
    ];
    final now = DateTime(2026, 12, 2);
    test('last month inside the budget (bills not counted)', () {
      final w = budgetWin(entries: entries, budget: 1200000, now: now);
      expect(w?.month, '2026-11');
      expect(w?.spent, 1000000);
    });
    test('over, no budget, cheered already, nothing spent', () {
      expect(budgetWin(entries: entries, budget: 900000, now: now), isNull);
      expect(budgetWin(entries: entries, budget: null, now: now), isNull);
      expect(
          budgetWin(
              entries: entries,
              budget: 1200000,
              now: now,
              cheeredMonth: '2026-11'),
          isNull);
      expect(
          budgetWin(
              entries: entries, budget: 1200000, now: DateTime(2026, 11, 2)),
          isNull);
    });
  });
}
