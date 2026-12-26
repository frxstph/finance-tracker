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
import 'package:flutter/rendering.dart';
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
    Map<String, String> settings = const <String, String>{},
  })  : settingRows = Map<String, String>.of(settings),
        accountRows = List<PayAccount>.of(accounts),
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
  final Map<String, String> settingRows;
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
  FakePrefs({this.countMode = false});

  @override
  final bool countMode;
  @override
  bool get modeAsked => true;
  @override
  bool get setupSeen => true;
  @override
  bool tipSeen(String id) => true;
  @override
  int get usdRate => 6400;
  @override
  bool get reminders => true;
  @override
  bool get startHidden => false;
  @override
  ThemeMode get theme => ThemeMode.system;
  @override
  bool get paydayNudge => true;
  @override
  bool get checkIn => true;
  @override
  int get checkInMinutes => 21 * 60;
  @override
  bool get autoBackup => true;
  @override
  DateTime? backupAt(int bookId) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakePrefs.${invocation.memberName}');
}

class FakeBooks extends ChangeNotifier implements BooksController {
  @override
  List<Book> get books => const <Book>[
        Book(id: 1, name: 'Personal'),
        Book(id: 2, name: 'Sample shop'),
      ];
  @override
  Book get active => books.first;
  @override
  bool get several => true;
  @override
  bool takePendingSetup() => false;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakeBooks.${invocation.memberName}');
}

class FakeLock extends ChangeNotifier implements LockController {
  @override
  bool get enabled => true;
  @override
  bool get locked => false;
  @override
  int get digits => 4;
  @override
  bool get biometrics => false;
  @override
  bool get biometricsAvailable => true;
  @override
  DateTime? get waitUntil => null;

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

/// The phone every screen is tested on: 360 x 800, with the status bar on
/// top and Android's three buttons at the bottom. Android draws the app
/// behind both, so a screen has to stay clear of them by itself.
const double phoneWidth = 360;
const double phoneHeight = 800;
const double statusBar = 32;
const double phoneButtons = 45;
const double _dpr = 3;

/// Draws something around the app when set (the phone's own bars, for
/// pictures of the screens).
Widget Function(Widget app)? phoneFrame;

/// Shows [home] the way the app does, on that phone.
Future<void> pumpApp(
  WidgetTester tester, {
  required AppState state,
  required Widget home,
  bool countMode = false,
  Brightness brightness = Brightness.light,
}) async {
  const bars =
      FakeViewPadding(top: statusBar * _dpr, bottom: phoneButtons * _dpr);
  tester.view
    ..devicePixelRatio = _dpr
    ..physicalSize = const Size(phoneWidth * _dpr, phoneHeight * _dpr)
    ..padding = bars
    ..viewPadding = bars;
  addTearDown(tester.view.reset);
  final app = BooksScope(
    controller: FakeBooks(),
    child: PrefsScope(
      prefs: FakePrefs(countMode: countMode),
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
  );
  await tester.pumpWidget(phoneFrame?.call(app) ?? app);
  await settle(tester);
}

/// The number keyboard comes up. As on Android, it covers the phone's
/// buttons, so the padding they took goes away.
Future<void> openKeyboard(WidgetTester tester, {double height = 290}) async {
  tester.view
    ..viewInsets = FakeViewPadding(bottom: height * _dpr)
    ..padding = const FakeViewPadding(top: statusBar * _dpr);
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

// ------------------------------------------------------- layout checks

bool _onTopRoute(Element e) => ModalRoute.of(e)?.isCurrent ?? true;

/// Scrolls every list on the top page or sheet to its end.
Future<void> scrollToEnd(WidgetTester tester) async {
  for (var pass = 0; pass < 10; pass++) {
    var moved = false;
    for (final e in find.byType(Scrollable).evaluate().toList()) {
      if (!_onTopRoute(e)) continue;
      final pos = ((e as StatefulElement).state as ScrollableState).position;
      if (pos.axis != Axis.vertical || !pos.hasContentDimensions) continue;
      if (pos.pixels >= pos.maxScrollExtent - 0.5) continue;
      pos.jumpTo(pos.maxScrollExtent);
      moved = true;
    }
    await tester.pump(const Duration(milliseconds: 250));
    if (!moved) return;
  }
}

/// The part of [box] that is really on screen: cut by each list it's in.
Rect _visiblePart(RenderBox box) {
  var rect = box.localToGlobal(Offset.zero) & box.size;
  RenderObject? p = box.parent;
  while (p != null) {
    if (p is RenderAbstractViewport && p is RenderBox) {
      final view = p as RenderBox;
      rect = rect.intersect(view.localToGlobal(Offset.zero) & view.size);
    }
    p = p.parent;
  }
  return rect;
}

/// Something you tap or type in.
bool _isControl(Widget w) =>
    w is ButtonStyleButton ||
    w is TextField ||
    w is Switch ||
    w is Checkbox ||
    w is FloatingActionButton ||
    w is RawChip ||
    (w is ListTile && w.onTap != null) ||
    (w is InkWell && w.onTap != null);

String _textIn(Element e) {
  final words = <String>[];
  void visit(Element x) {
    final w = x.widget;
    if (w is Text && words.length < 4) words.add(w.data ?? w.textSpan!.toPlainText());
    x.visitChildren(visit);
  }

  visit(e);
  return words.join(' ');
}

/// Every control on the top page or sheet stays clear of the status bar and
/// the phone's buttons (or the keyboard, while it's open).
void expectClearOfPhoneButtons(WidgetTester tester, String on) {
  final keyboard = tester.view.viewInsets.bottom / _dpr;
  final limit = phoneHeight - (keyboard > 0 ? keyboard : phoneButtons);
  final hidden = <String>[];
  for (final e in find.byWidgetPredicate(_isControl).evaluate()) {
    if (!_onTopRoute(e)) continue;
    final box = e.renderObject;
    if (box is! RenderBox || !box.hasSize) continue;
    final r = _visiblePart(box);
    if (r.width < 1 || r.height < 1) continue;
    if (r.bottom > limit + 0.5) {
      hidden.add('"${_textIn(e)}" (${e.widget.runtimeType}) goes '
          '${(r.bottom - limit).round()} under');
    } else if (r.top < statusBar - 0.5) {
      hidden.add('"${_textIn(e)}" (${e.widget.runtimeType}) is under the '
          'status bar');
    }
  }
  expect(hidden, isEmpty, reason: '$on: something is behind the phone’s bars');
}

/// Every amount on the top page or sheet is whole: not broken over two lines
/// ("December +" / "₱9,888.82") and not cut short ("₱2,145.1…").
void expectAmountsWhole(WidgetTester tester, String on) {
  final amount = RegExp(r'[▲▼] ?[\d,.]+|[+−(]*₱?\d[\d,]*(?:\.\d\d)?\)?');
  final wrong = <String>[];
  for (final e in find.byType(RichText).evaluate()) {
    if (!_onTopRoute(e)) continue;
    final p = e.renderObject;
    if (p is! RenderParagraph || !p.hasSize) continue;
    final text = p.text.toPlainText();
    if (!text.contains(RegExp(r'₱|\d,\d{3}'))) continue;
    final oneLine = p.maxLines == 1 || !p.softWrap;
    if (oneLine && p.getMaxIntrinsicWidth(double.infinity) > p.size.width + 1) {
      wrong.add('"$text" is cut short');
      continue;
    }
    for (final m in amount.allMatches(text)) {
      if (m.end - m.start < 3) continue;
      final boxes = p.getBoxesForSelection(
          TextSelection(baseOffset: m.start, extentOffset: m.end));
      final broken = boxes.any((a) => boxes.any((b) => b.top >= a.bottom - 2));
      if (broken) wrong.add('"${m[0]}" in "$text" is broken over two lines');
    }
  }
  expect(wrong, isEmpty, reason: '$on: amounts that don’t fit');
}

/// Where each card on the top page is, without its margin. A card inside
/// another card is left out.
List<(String, Rect)> cardRects(WidgetTester tester) {
  final out = <(String, Rect)>[];
  for (final e in find.byType(Card).evaluate()) {
    if (!_onTopRoute(e)) continue;
    if (e.findAncestorWidgetOfExactType<Card>() != null) continue;
    RenderBox? shape;
    void visit(Element x) {
      if (shape != null) return;
      if (x.widget is Material) {
        shape = x.renderObject as RenderBox?;
        return;
      }
      x.visitChildren(visit);
    }

    e.visitChildren(visit);
    final box = shape;
    if (box == null || !box.hasSize) continue;
    out.add((_textIn(e), box.localToGlobal(Offset.zero) & box.size));
  }
  return out;
}

/// Goes down the top page or sheet about half a screen at a time, from the
/// top to the very end, and runs [look] at each stop. Lists only build what's
/// near the screen, so looking at the two ends misses the middle. Stops early
/// once [until] is true.
Future<void> walkDown(WidgetTester tester, void Function() look,
    {bool Function()? until}) async {
  look();
  for (var stop = 0; stop < 40; stop++) {
    var moved = false;
    for (final e in find.byType(Scrollable).evaluate().toList()) {
      if (!_onTopRoute(e)) continue;
      final pos = ((e as StatefulElement).state as ScrollableState).position;
      if (pos.axis != Axis.vertical || !pos.hasContentDimensions) continue;
      if (pos.pixels >= pos.maxScrollExtent - 0.5) continue;
      final next = pos.pixels + 320;
      pos.jumpTo(next < pos.maxScrollExtent ? next : pos.maxScrollExtent);
      moved = true;
    }
    await tester.pump(const Duration(milliseconds: 250));
    if (!moved) return;
    look();
    if (until != null && until()) return;
  }
}

/// [cards] (from every stop on one page) share the same left and right
/// edges; two side by side share the outer ones.
void expectCardsLineUp(List<(String, Rect)> cards, String on) {
  if (cards.isEmpty) return;
  final left = cards.map((c) => c.$2.left).reduce((a, b) => a < b ? a : b);
  final right = cards.map((c) => c.$2.right).reduce((a, b) => a > b ? a : b);
  final off = <String>{
    for (final (name, r) in cards)
      if ((r.left - left).abs() > 0.5 && (r.right - right).abs() > 0.5)
        '"$name" is at ${r.left.round()}–${r.right.round()}, the others at '
            '${left.round()}–${right.round()}',
  };
  expect(off, isEmpty, reason: '$on: cards that don’t line up');
  expect(left, closeTo(phoneWidth - right, 0.5),
      reason: '$on: more space on one side than the other');
}
