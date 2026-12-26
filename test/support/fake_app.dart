import 'dart:convert';
import 'dart:io';

import 'package:finance_tracker/data/app_prefs.dart';
import 'package:finance_tracker/data/backup.dart';
import 'package:finance_tracker/data/books.dart';
import 'package:finance_tracker/data/photos.dart';
import 'package:finance_tracker/data/repository.dart';
import 'package:finance_tracker/domain/models.dart';
import 'package:finance_tracker/state/app_state.dart';
import 'package:finance_tracker/state/books_controller.dart';
import 'package:finance_tracker/state/lock_controller.dart';
import 'package:finance_tracker/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stand-ins for the phone's database, settings and lock, so AppState and
/// whole screens can be tested. Made-up names and amounts only.

/// Keeps everything in memory.
class FakeRepository implements Repository {
  FakeRepository({
    List<PayAccount> accounts = const <PayAccount>[],
    List<IncomeSource> incomes = const <IncomeSource>[],
    List<Bill> bills = const <Bill>[],
    List<Loan> loans = const <Loan>[],
    List<Debt> debts = const <Debt>[],
    List<Entry> entries = const <Entry>[],
  })  : accountRows = List<PayAccount>.of(accounts),
        incomeRows = List<IncomeSource>.of(incomes),
        billRows = List<Bill>.of(bills),
        loanRows = List<Loan>.of(loans),
        debtRows = List<Debt>.of(debts),
        entryRows = List<Entry>.of(entries);

  final List<PayAccount> accountRows;
  final List<IncomeSource> incomeRows;
  final List<Bill> billRows;
  final List<Loan> loanRows;
  final List<Debt> debtRows;
  final List<Entry> entryRows;
  final Map<String, String> settingRows = <String, String>{};
  int _nextId = 1000;

  /// Through the same map a database row goes through.
  Entry _stored(Entry e) =>
      Entry.fromMap(Map<String, Object?>.of(e.toMap())..['id'] = e.id ?? _nextId++);

  @override
  Future<List<PayAccount>> accounts() async => List<PayAccount>.of(accountRows);

  @override
  Future<List<IncomeSource>> incomes() async =>
      List<IncomeSource>.of(incomeRows);

  @override
  Future<List<Bill>> bills() async => List<Bill>.of(billRows);

  @override
  Future<List<Loan>> loans() async => List<Loan>.of(loanRows);

  @override
  Future<List<Debt>> debts() async => List<Debt>.of(debtRows);

  @override
  Future<List<Entry>> entries() async => List<Entry>.of(entryRows)
    ..sort((a, b) {
      final d = b.date.compareTo(a.date);
      return d != 0 ? d : (b.id ?? 0).compareTo(a.id ?? 0);
    });

  @override
  Future<Map<String, String>> settings() async =>
      Map<String, String>.of(settingRows);

  @override
  Future<void> setSetting(String key, String? value) async {
    value == null ? settingRows.remove(key) : settingRows[key] = value;
  }

  @override
  Future<int> insertEntry(Entry entry) async {
    final e = _stored(entry);
    entryRows.add(e);
    return e.id!;
  }

  @override
  Future<void> updateEntry(Entry entry) async {
    entryRows[entryRows.indexWhere((e) => e.id == entry.id)] = _stored(entry);
  }

  @override
  Future<int> insertLoanWithReceipt(Loan loan, {Entry? received}) async {
    final id = _nextId++;
    loanRows.add(loan.copyWith(id: id));
    if (received != null) await insertEntry(received.copyWith(loanId: id));
    return id;
  }

  @override
  Future<void> updateLoan(Loan loan) async {
    loanRows[loanRows.indexWhere((l) => l.id == loan.id)] = loan;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakeRepository.${invocation.memberName}');
}

class FakePrefs extends ChangeNotifier implements AppPrefs {
  @override
  bool get countMode => false;
  @override
  bool get modeAsked => true;
  @override
  bool get setupSeen => true;
  @override
  bool tipSeen(String id) => true;
  @override
  int get usdRate => 6400;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakePrefs.${invocation.memberName}');
}

class FakeBooks extends ChangeNotifier implements BooksController {
  static const Book _book = Book(id: 1, name: 'Personal');

  @override
  List<Book> get books => const <Book>[_book];
  @override
  Book get active => _book;
  @override
  bool get several => false;
  @override
  bool takePendingSetup() => false;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakeBooks.${invocation.memberName}');
}

class FakeLock extends ChangeNotifier implements LockController {
  @override
  bool get locked => false;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakeLock.${invocation.memberName}');
}

/// An AppState on top of [repo], already loaded.
Future<AppState> loadState(FakeRepository repo) async {
  final photos = PhotoStore(Directory.systemTemp.path);
  final state = AppState(
    repository: repo,
    photos: photos,
    backup: BackupService(repo, photos),
  );
  await state.load();
  return state;
}

/// The app's real fonts, so text takes the room it does on a phone and a
/// row that would spill over fails the test.
Future<void> loadAppFonts() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final families =
      jsonDecode(await rootBundle.loadString('FontManifest.json')) as List<Object?>;
  for (final f in families.cast<Map<String, Object?>>()) {
    final loader = FontLoader(f['family']! as String);
    for (final font in (f['fonts']! as List<Object?>).cast<Map<String, Object?>>()) {
      loader.addFont(rootBundle.load(font['asset']! as String));
    }
    await loader.load();
  }
}

/// Shows [home] the way the app does, on a 360 x 780 phone.
Future<void> pumpApp(
  WidgetTester tester, {
  required AppState state,
  required Widget home,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(BooksScope(
    controller: FakeBooks(),
    child: PrefsScope(
      prefs: FakePrefs(),
      child: LockScope(
        controller: FakeLock(),
        child: AppScope(
          state: state,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildTheme(brightness),
            home: home,
          ),
        ),
      ),
    ),
  ));
  await settle(tester);
}

/// Lets screens open and animations finish (some never stop on their own,
/// so not pumpAndSettle).
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}
