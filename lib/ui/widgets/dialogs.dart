import 'package:flutter/material.dart';

/// Asks a yes/no question. Returns true only when confirmed.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      return AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: scheme.error,
                    foregroundColor: scheme.onError,
                  )
                : null,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return result ?? false;
}

/// A message with Undo for 5 seconds. [onUndo] runs if Undo is tapped;
/// [onGone] runs once the message closes any other way. Pass the
/// [messenger] captured before a page closes, when [context] may be gone.
void showUndo(
  BuildContext context,
  String message, {
  required Future<void> Function() onUndo,
  VoidCallback? onGone,
  ScaffoldMessengerState? messenger,
}) {
  final m = messenger ?? ScaffoldMessenger.of(context);
  m.hideCurrentSnackBar();
  var open = true;
  final controller = m.showSnackBar(SnackBar(
    content: Text(message),
    duration: const Duration(seconds: 5),
    action: SnackBarAction(label: 'Undo', onPressed: () => onUndo()),
  ));
  controller.closed.then((reason) {
    open = false;
    if (reason != SnackBarClosedReason.action) onGone?.call();
  });
  // Newer Flutter keeps a message with an action open until tapped;
  // close it after 5 seconds either way.
  Future<void>.delayed(const Duration(seconds: 5), () {
    if (open) controller.close();
  });
}

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
