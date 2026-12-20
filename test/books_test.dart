import 'package:finance_tracker/data/books.dart';
import 'package:finance_tracker/data/lock_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the first books keep the original files', () {
    expect(bookDatabaseFile(1), 'finance.db');
    expect(bookReceiptsFolder(1), 'receipts');
    expect(bookDatabaseFile(3), 'finance_3.db');
    expect(bookReceiptsFolder(3), 'receipts_3');
  });

  test('next id is one past the highest', () {
    expect(nextBookId(const <Book>[Book(id: 1, name: 'Personal')]), 2);
    expect(
        nextBookId(const <Book>[
          Book(id: 1, name: 'Personal'),
          Book(id: 4, name: 'Business'),
        ]),
        5);
  });

  test('a PIN of its own checks against the salted hash', () {
    final salt = newSalt();
    final b = Book(
        id: 2, name: 'Business', pinSalt: salt, pinHash: hashPin('4821', salt));
    expect(b.locked, isTrue);
    expect(b.checkPin('4821'), isTrue);
    expect(b.checkPin('0000'), isFalse);
    expect(b.copyWith(clearPin: true).locked, isFalse);
    expect(const Book(id: 1, name: 'Personal').checkPin('4821'), isFalse);
  });

  test('json round-trip, and bad rows are skipped', () {
    final salt = newSalt();
    final b = Book(
        id: 2, name: 'Business', pinSalt: salt, pinHash: hashPin('1234', salt));
    final back = Book.fromJson(b.toJson())!;
    expect(back.id, 2);
    expect(back.name, 'Business');
    expect(back.checkPin('1234'), isTrue);
    expect(Book.fromJson(<String, Object?>{'id': 0, 'name': 'X'}), isNull);
    expect(Book.fromJson(<String, Object?>{'id': 3, 'name': '  '}), isNull);
    expect(Book.fromJson('nope'), isNull);
    // A hash without its salt is ignored rather than locking you out.
    expect(
        Book.fromJson(<String, Object?>{'id': 3, 'name': 'X', 'pin_hash': 'h'})!
            .locked,
        isFalse);
  });
}
