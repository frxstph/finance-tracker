import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'db.dart';
import 'lock_store.dart';
import 'photos.dart';

/// One set of books (a profile): its own database and receipts folder.
/// Book 1 uses the original files, so people who never add a book keep
/// everything exactly where it was.
class Book {
  const Book({required this.id, required this.name, this.pinHash, this.pinSalt});

  final int id;
  final String name;

  /// Its own PIN (salted SHA-256), or null when it has none.
  final String? pinHash;
  final String? pinSalt;

  bool get locked => pinHash != null && pinSalt != null;

  String get databaseFile => bookDatabaseFile(id);
  String get receiptsFolder => bookReceiptsFolder(id);

  bool checkPin(String pin) =>
      locked && hashPin(pin, pinSalt!) == pinHash;

  Book copyWith({String? name, String? pinHash, String? pinSalt, bool clearPin = false}) {
    return Book(
      id: id,
      name: name ?? this.name,
      pinHash: clearPin ? null : (pinHash ?? this.pinHash),
      pinSalt: clearPin ? null : (pinSalt ?? this.pinSalt),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        if (pinHash != null) 'pin_hash': pinHash,
        if (pinSalt != null) 'pin_salt': pinSalt,
      };

  static Book? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final name = raw['name'];
    if (id is! int || id < 1 || name is! String || name.trim().isEmpty) {
      return null;
    }
    final hash = raw['pin_hash'];
    final salt = raw['pin_salt'];
    return Book(
      id: id,
      name: name.trim(),
      pinHash: hash is String && salt is String ? hash : null,
      pinSalt: hash is String && salt is String ? salt : null,
    );
  }
}

/// "finance.db" for book 1, "finance_<id>.db" for the rest.
String bookDatabaseFile(int id) =>
    id == 1 ? databaseFileName : 'finance_$id.db';

/// "receipts" for book 1, "receipts_<id>" for the rest.
String bookReceiptsFolder(int id) =>
    id == 1 ? receiptsFolderName : '${receiptsFolderName}_$id';

/// The next free id.
int nextBookId(Iterable<Book> books) {
  var max = 0;
  for (final b in books) {
    if (b.id > max) max = b.id;
  }
  return max + 1;
}

/// The list of books and which one is open, kept in `books.json` in the
/// app's documents folder. With no file there is one book, "Personal".
class BookStore {
  BookStore._(this._file, this.books, this.activeId);

  final File _file;
  List<Book> books;
  int activeId;

  static const Book first = Book(id: 1, name: 'Personal');

  static Future<BookStore> open() async {
    final docs = await getApplicationDocumentsDirectory();
    final file = File(p.join(docs.path, 'books.json'));
    var books = <Book>[first];
    var active = 1;
    try {
      if (await file.exists()) {
        final json = jsonDecode(await file.readAsString());
        if (json is Map) {
          final list = <Book>[
            for (final raw in (json['books'] as List? ?? const <Object?>[]))
              if (Book.fromJson(raw) != null) Book.fromJson(raw)!,
          ];
          if (list.isNotEmpty) books = list;
          final a = json['active'];
          if (a is int && books.any((b) => b.id == a)) active = a;
        }
      }
    } catch (_) {
      // A damaged list falls back to the first book; its data is untouched.
    }
    if (!books.any((b) => b.id == 1)) books.insert(0, first);
    return BookStore._(file, books, active);
  }

  Book get active => books.firstWhere((b) => b.id == activeId,
      orElse: () => books.first);

  Book? byId(int id) {
    for (final b in books) {
      if (b.id == id) return b;
    }
    return null;
  }

  Future<void> save() async {
    await _file.writeAsString(
      jsonEncode(<String, Object?>{
        'active': activeId,
        'books': <Object?>[for (final b in books) b.toJson()],
      }),
      flush: true,
    );
  }

  /// Removes a book's files: its database and receipts folder.
  Future<void> deleteFiles(Book book) async {
    if (book.id == 1) return;
    await deleteAppDatabase(book.databaseFile);
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, book.receiptsFolder));
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}
