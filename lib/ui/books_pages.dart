import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/books.dart';
import '../state/app_state.dart';
import '../state/books_controller.dart';
import 'widgets/app_sheet.dart';
import 'widgets/dialogs.dart';

/// "Switch books": every book, the open one ticked, and Add books.
Future<void> showBooksSheet(BuildContext context) {
  return showAppSheet<void>(context, builder: (_) => const _BooksSheet());
}

Widget _letter(BuildContext context, String name) {
  final theme = Theme.of(context);
  return CircleAvatar(
    radius: 18,
    backgroundColor: theme.colorScheme.surfaceContainerHighest,
    foregroundColor: theme.colorScheme.onSurface,
    child: Text(name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase(),
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
  );
}

class _BooksSheet extends StatelessWidget {
  const _BooksSheet();

  Future<void> _open(BuildContext context, Book book) async {
    final books = BooksScope.read(context);
    final nav = Navigator.of(context);
    if (book.id == books.active.id) {
      nav.pop();
      return;
    }
    if (book.locked) {
      final ok = await askBookPin(context, book);
      if (!ok) return;
    }
    nav.pop();
    await books.switchTo(book);
  }

  @override
  Widget build(BuildContext context) {
    final books = BooksScope.of(context);
    final theme = Theme.of(context);
    final active = books.active;
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Switch books', style: theme.textTheme.titleLarge),
          ),
          for (final b in books.books)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              selected: b.id == active.id,
              selectedTileColor: theme.colorScheme.primaryContainer,
              leading: _letter(context, b.name),
              title: Text(b.name),
              subtitle: Text(b.id == active.id
                  ? 'Open now'
                  : b.locked
                      ? 'Has its own PIN'
                      : 'Tap to open'),
              trailing: b.id == active.id
                  ? Icon(Icons.check, color: theme.colorScheme.primary)
                  : b.locked
                      ? const Icon(Icons.lock_outline)
                      : null,
              onTap: () => _open(context, b),
            ),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            leading: Icon(Icons.add, color: theme.colorScheme.primary),
            title: Text('Add books',
                style: TextStyle(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600)),
            onTap: () {
              Navigator.of(context).pop();
              showNewBookPage(context);
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: Text(
              'Each book has its own accounts, entries, bills, loans and '
              'budget. Nothing mixes.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks for [book]'s own PIN. True when it matched.
Future<bool> askBookPin(BuildContext context, Book book) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _PinDialog(
      title: 'Open ${book.name}',
      message: 'Enter the PIN for these books.',
      check: book.checkPin,
    ),
  );
  return ok == true;
}

class _PinDialog extends StatefulWidget {
  const _PinDialog({
    required this.title,
    required this.message,
    required this.check,
  });

  final String title;
  final String message;
  final bool Function(String pin) check;

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final TextEditingController _pin = TextEditingController();
  String? _error;
  int _wrong = 0;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  void _submit() {
    if (widget.check(_pin.text)) {
      Navigator.of(context).pop(true);
      return;
    }
    _wrong++;
    setState(() {
      _pin.clear();
      _error = _wrong >= 5 ? 'Wrong PIN. Try again later.' : 'Wrong PIN';
    });
    if (_wrong >= 5) Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(widget.message),
          const SizedBox(height: 12),
          TextField(
            controller: _pin,
            autofocus: true,
            obscureText: true,
            keyboardType: TextInputType.number,
            inputFormatters: <TextInputFormatter>[
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            decoration: InputDecoration(
              labelText: 'PIN',
              errorText: _error,
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Open')),
      ],
    );
  }
}

/// Asks for a new 4 or 6 digit PIN twice. Null when cancelled.
Future<String?> askNewBookPin(BuildContext context) {
  return showDialog<String>(
    context: context,
    builder: (_) => const _NewPinDialog(),
  );
}

class _NewPinDialog extends StatefulWidget {
  const _NewPinDialog();

  @override
  State<_NewPinDialog> createState() => _NewPinDialogState();
}

class _NewPinDialogState extends State<_NewPinDialog> {
  final TextEditingController _a = TextEditingController();
  final TextEditingController _b = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  void _submit() {
    final pin = _a.text;
    if (pin.length != 4 && pin.length != 6) {
      setState(() => _error = 'Use 4 or 6 digits');
      return;
    }
    if (pin != _b.text) {
      setState(() => _error = 'The two PINs don’t match');
      return;
    }
    Navigator.of(context).pop(pin);
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration deco(String label, {String? error}) => InputDecoration(
          labelText: label,
          errorText: error,
          border: const OutlineInputBorder(),
        );
    final formatters = <TextInputFormatter>[
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(6),
    ];
    return AlertDialog(
      title: const Text('PIN for these books'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextField(
            controller: _a,
            autofocus: true,
            obscureText: true,
            keyboardType: TextInputType.number,
            inputFormatters: formatters,
            decoration: deco('4 or 6 digits'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _b,
            obscureText: true,
            keyboardType: TextInputType.number,
            inputFormatters: formatters,
            decoration: deco('Again', error: _error),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}

/// "New books": a name, start with nothing or a copy of your account names,
/// and an optional PIN of its own.
Future<void> showNewBookPage(BuildContext context) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => const _NewBookPage(),
    ),
  );
}

class _NewBookPage extends StatefulWidget {
  const _NewBookPage();

  @override
  State<_NewBookPage> createState() => _NewBookPageState();
}

class _NewBookPageState extends State<_NewBookPage> {
  final TextEditingController _name = TextEditingController();
  bool _copy = false;
  bool _lock = false;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_saving) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a name');
      return;
    }
    String? pin;
    if (_lock) {
      pin = await askNewBookPin(context);
      if (pin == null) return;
    }
    if (!mounted) return;
    setState(() => _saving = true);
    try {
      // Opening the new books rebuilds the app from its Dashboard.
      await BooksScope.read(context).create(name, copyAccounts: _copy, pin: pin);
    } on ActionNotAllowed catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, 'Could not create: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    Widget choice(bool value, String title, String sub) {
      final on = _copy == value;
      return Card(
        margin: const EdgeInsets.only(bottom: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: on ? theme.colorScheme.primary : theme.colorScheme.outlineVariant,
            width: on ? 2 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _copy = value),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(title,
                          style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: on ? FontWeight.w600 : null)),
                      const SizedBox(height: 2),
                      Text(sub,
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: muted)),
                    ],
                  ),
                ),
                if (on) Icon(Icons.check, color: theme.colorScheme.primary),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('New books'),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: _saving ? null : _create,
              child: const Text('Create'),
            ),
          ),
        ],
      ),
      body: SafeArea(top: false, child: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: 'Name',
              hintText: 'Business',
              errorText: _error,
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() => _error = null),
          ),
          const SizedBox(height: 16),
          Text('Start with', style: theme.textTheme.bodySmall?.copyWith(color: muted)),
          const SizedBox(height: 6),
          choice(false, 'Nothing', 'A clean start. You add its accounts and bills.'),
          choice(true, 'Copy my accounts',
              'Same account names (GCash, BPI…) at ₱0. No entries.'),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _lock,
            onChanged: (v) => setState(() => _lock = v),
            title: const Text('Lock with its own PIN'),
            subtitle: const Text('Asked when you switch to it.'),
          ),
          const SizedBox(height: 8),
          Text(
            'The widget and reminders follow the books you have open. You '
            'can rename, lock or delete books later in Settings › Books.',
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      )),
    );
  }
}

/// Settings › Books: rename, lock and delete.
Future<void> showBooksPage(BuildContext context) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const _BooksPage()),
  );
}

enum _BookAction { open, rename, setPin, removePin, delete }

class _BooksPage extends StatelessWidget {
  const _BooksPage();

  Future<void> _act(BuildContext context, Book book, _BookAction action) async {
    final books = BooksScope.read(context);
    try {
      switch (action) {
        case _BookAction.open:
          if (book.locked && !await askBookPin(context, book)) return;
          await books.switchTo(book);
        case _BookAction.rename:
          final name = await _askName(context, book.name);
          if (name == null) return;
          await books.rename(book, name);
        case _BookAction.setPin:
          final pin = await askNewBookPin(context);
          if (pin == null) return;
          await books.setPin(book, pin);
        case _BookAction.removePin:
          if (!await askBookPin(context, book)) return;
          await books.setPin(book, null);
        case _BookAction.delete:
          if (book.locked && !await askBookPin(context, book)) return;
          if (!context.mounted) return;
          final ok = await confirm(
            context,
            title: 'Delete ${book.name}?',
            message: 'Everything in these books will be deleted: accounts, '
                'entries, bills, loans and receipt photos. Export a backup '
                'first if you might need it.',
            confirmLabel: 'Delete',
            destructive: true,
          );
          if (!ok) return;
          await books.delete(book);
          if (!context.mounted) return;
          showMessage(context, '${book.name} deleted');
      }
    } on ActionNotAllowed catch (e) {
      if (!context.mounted) return;
      showMessage(context, e.message);
    }
  }

  /// The line under a book's name; no empty line when there's nothing to say.
  Widget? _note(List<String> parts) =>
      parts.isEmpty ? null : Text(parts.join(' · '));

  @override
  Widget build(BuildContext context) {
    final books = BooksScope.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Books')),
      body: SafeArea(top: false, child: ListView(
        children: <Widget>[
          for (final b in books.books)
            ListTile(
              leading: _letter(context, b.name),
              title: Text(b.name),
              subtitle: _note(<String>[
                if (b.id == books.active.id) 'Open now',
                if (b.locked) 'Own PIN',
                if (b.id == 1) 'Your first books',
              ]),
              trailing: PopupMenuButton<_BookAction>(
                onSelected: (a) => _act(context, b, a),
                itemBuilder: (_) => <PopupMenuEntry<_BookAction>>[
                  if (b.id != books.active.id)
                    const PopupMenuItem<_BookAction>(
                        value: _BookAction.open, child: Text('Open')),
                  const PopupMenuItem<_BookAction>(
                      value: _BookAction.rename, child: Text('Rename')),
                  if (b.id != 1 && !b.locked)
                    const PopupMenuItem<_BookAction>(
                        value: _BookAction.setPin, child: Text('Add a PIN')),
                  if (b.locked)
                    const PopupMenuItem<_BookAction>(
                        value: _BookAction.removePin,
                        child: Text('Remove its PIN')),
                  if (b.id != 1 && b.id != books.active.id)
                    const PopupMenuItem<_BookAction>(
                        value: _BookAction.delete, child: Text('Delete')),
                ],
              ),
            ),
          ListTile(
            leading: Icon(Icons.add, color: theme.colorScheme.primary),
            title: const Text('Add books'),
            onTap: () => showNewBookPage(context),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Text(
              'Backups and CSV exports are made per book: export from each '
              'book you want to keep. Your first books use the app lock in '
              'Settings instead of a PIN of their own.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      )),
    );
  }
}

Future<String?> _askName(BuildContext context, String current) async {
  final controller = TextEditingController(text: current);
  final name = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Rename'),
      content: TextField(
        controller: controller,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(
          labelText: 'Name',
          border: OutlineInputBorder(),
        ),
        onSubmitted: (v) => Navigator.of(dialogContext).pop(v),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(controller.text),
          child: const Text('Save'),
        ),
      ],
    ),
  );
  return name;
}
