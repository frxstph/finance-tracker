import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:sqflite/sqflite.dart';

import '../data/app_prefs.dart';
import '../data/backup.dart';
import '../data/books.dart';
import '../data/db.dart';
import '../data/device_bridge.dart';
import '../data/lock_store.dart';
import '../data/photos.dart';
import '../data/repository.dart';
import '../domain/models.dart';
import 'app_state.dart';
import 'device_sync.dart';
import 'lock_controller.dart';

/// Profiles ("books"): separate sets of everything. Keeps the open book's
/// database, AppState and widget/reminder sync, and swaps them on switch.
class BooksController extends ChangeNotifier {
  BooksController(this._store, {required this.lock, required this.prefs}) {
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(weeklyBackup()));
  }

  // ignore: unused_field
  late final AppLifecycleListener _lifecycle;

  /// True right after a new book is made: the home screen opens the
  /// 3-step setup once.
  bool _pendingSetup = false;

  /// Takes the "show setup" flag (true once after creating a book).
  bool takePendingSetup() {
    final v = _pendingSetup;
    _pendingSetup = false;
    return v;
  }

  bool _backingUp = false;

  /// Saves a backup of the open book to Download › Finance backups when the
  /// last one is a week old (or there is none), keeping the newest four.
  /// Runs when the app opens or comes back to the front.
  Future<void> weeklyBackup() async {
    final state = _state;
    if (!prefs.autoBackup || state == null || !state.loaded || _backingUp) {
      return;
    }
    final book = active;
    final last = prefs.backupAt(book.id);
    final now = DateTime.now();
    if (last != null && now.difference(last) < const Duration(days: 7)) return;
    if (state.allEntries.isEmpty && state.bills.isEmpty && state.incomes.isEmpty) {
      return;
    }
    _backingUp = true;
    try {
      final file = await state.makeBackupFile();
      final prefix = 'finance-${backupSlug(book.name)}-';
      final day = '${now.year.toString().padLeft(4, '0')}-'
          '${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}';
      final ok = await DeviceBridge.saveBackup(
        path: file.path,
        name: '$prefix$day.zip',
        prefix: prefix,
      );
      try {
        await file.delete();
      } catch (_) {}
      if (ok) await prefs.markBackup(book.id, now);
    } catch (_) {
      // Try again next time the app opens.
    } finally {
      _backingUp = false;
    }
  }

  final BookStore _store;
  final LockController lock;
  final AppPrefs prefs;

  Database? _db;
  AppState? _state;
  DeviceSync? _sync;

  /// Changes on every switch so the app rebuilds from the Dashboard.
  int generation = 0;

  AppState get state => _state!;
  List<Book> get books => List<Book>.unmodifiable(_store.books);
  Book get active => _store.active;
  bool get several => _store.books.length > 1;

  /// Opens the last book used, unless it has its own PIN: then the app
  /// starts in the first book and asks for the PIN when you switch.
  Future<void> start() async {
    var book = _store.active;
    if (book.locked) book = _store.byId(1) ?? _store.books.first;
    await _open(book);
  }

  Future<void> _open(Book book) async {
    final db = await openAppDatabase(fileName: book.databaseFile);
    final photos = await PhotoStore.open(folder: book.receiptsFolder);
    final repo = Repository(db);
    final state = AppState(
      repository: repo,
      photos: photos,
      backup: BackupService(repo, photos),
    );
    final oldDb = _db;
    _sync?.dispose();
    _db = db;
    _state = state;
    _sync = DeviceSync(state: state, lock: lock, prefs: prefs);
    _store.activeId = book.id;
    await _store.save();
    generation++;
    notifyListeners();
    // Load after the new app is showing; close the old book once its
    // screens are gone.
    await state.load();
    unawaited(weeklyBackup());
    if (oldDb != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await oldDb.close();
      });
    }
  }

  /// Opens [book]. A book with its own PIN must be unlocked by the caller.
  Future<void> switchTo(Book book) async {
    if (book.id == _store.activeId) return;
    await _open(book);
  }

  /// Adds a book and opens it. [copyAccounts] copies the open book's
  /// account names (no balances, no photos, no entries).
  Future<Book> create(
    String name, {
    bool copyAccounts = false,
    String? pin,
  }) async {
    final clean = name.trim();
    if (clean.isEmpty) throw const ActionNotAllowed('Enter a name');
    if (_store.books.any((b) => b.name.toLowerCase() == clean.toLowerCase())) {
      throw const ActionNotAllowed('You already have books with that name');
    }
    final accounts = copyAccounts ? _state?.accounts ?? const <PayAccount>[]
        : const <PayAccount>[];
    final salt = pin == null ? null : newSalt();
    final book = Book(
      id: nextBookId(_store.books),
      name: clean,
      pinSalt: salt,
      pinHash: pin == null ? null : hashPin(pin, salt!),
    );
    if (accounts.isNotEmpty) {
      final db = await openAppDatabase(fileName: book.databaseFile);
      final repo = Repository(db);
      for (final a in accounts) {
        await repo.insertAccount(
            PayAccount(name: a.name, details: a.details, usd: a.usd));
      }
      await db.close();
    }
    _store.books = <Book>[..._store.books, book];
    await _store.save();
    _pendingSetup = true;
    await _open(book);
    return book;
  }

  Future<void> rename(Book book, String name) async {
    final clean = name.trim();
    if (clean.isEmpty) throw const ActionNotAllowed('Enter a name');
    _replace(book.copyWith(name: clean));
    await _store.save();
    notifyListeners();
  }

  /// Sets (or with null removes) a book's own PIN. Book 1 uses the app lock
  /// in Settings instead.
  Future<void> setPin(Book book, String? pin) async {
    if (book.id == 1) return;
    if (pin == null) {
      _replace(book.copyWith(clearPin: true));
    } else {
      final salt = newSalt();
      _replace(book.copyWith(pinSalt: salt, pinHash: hashPin(pin, salt)));
    }
    await _store.save();
    notifyListeners();
  }

  /// Deletes a book and all its data. Not the first book, not the open one.
  Future<void> delete(Book book) async {
    if (book.id == 1) {
      throw const ActionNotAllowed('Your first books can’t be deleted.');
    }
    if (book.id == _store.activeId) {
      throw const ActionNotAllowed('Switch to other books first.');
    }
    await _store.deleteFiles(book);
    _store.books = <Book>[
      for (final b in _store.books)
        if (b.id != book.id) b,
    ];
    await _store.save();
    notifyListeners();
  }

  void _replace(Book book) {
    _store.books = <Book>[
      for (final b in _store.books) b.id == book.id ? book : b,
    ];
  }
}

/// Gives the screens the books controller.
class BooksScope extends InheritedNotifier<BooksController> {
  const BooksScope({
    super.key,
    required BooksController controller,
    required super.child,
  }) : super(notifier: controller);

  static BooksController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<BooksScope>();
    assert(scope != null, 'No BooksScope above this widget');
    return scope!.notifier!;
  }

  static BooksController read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<BooksScope>();
    assert(scope != null, 'No BooksScope above this widget');
    return scope!.notifier!;
  }
}

/// "Personal" → "personal", "Sari-sari Store" → "sari-sari-store": safe in a
/// file name.
String backupSlug(String name) {
  final s = name
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return s.isEmpty ? 'books' : s;
}
