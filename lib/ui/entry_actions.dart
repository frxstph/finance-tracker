import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/models.dart';
import '../state/app_state.dart';
import 'widgets/dialogs.dart';

/// "Delete this entry?" — asked before every delete. Undo stays as a
/// backup after.
Future<bool> askDeleteEntry(BuildContext context, Entry entry) => confirm(
      context,
      title: 'Delete this entry?',
      message: entry.hasPhoto
          ? 'The entry and its photo will be removed.'
          : 'The entry will be removed.',
      confirmLabel: 'Delete',
      destructive: true,
    );

/// Deletes [entry] (after [askDeleteEntry]) and offers Undo for a few seconds. Its photo is
/// kept until Undo is gone, so Undo brings the entry back whole.
/// [messenger]: pass one captured before a page closes.
Future<void> deleteEntryWithUndo(
  BuildContext context,
  Entry entry, {
  ScaffoldMessengerState? messenger,
}) async {
  final state = AppScope.read(context);
  final m = messenger ?? ScaffoldMessenger.of(context);
  final title = state.titleFor(entry);
  try {
    await state.deleteEntry(entry, keepPhoto: true);
  } catch (e) {
    m
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Could not delete: $e')));
    return;
  }
  HapticFeedback.lightImpact();
  if (!context.mounted && messenger == null) {
    await state.dropPhoto(entry.photo);
    return;
  }
  showUndo(
    context,
    'Deleted $title',
    messenger: m,
    onUndo: () => state.restoreEntry(entry),
    onGone: () => state.dropPhoto(entry.photo),
  );
}

/// After Pay, Received or Set aside: "Paid ₱3,000" with Undo, which removes
/// the entry just saved (and its photo).
void showSavedWithUndo(
  BuildContext context,
  ScaffoldMessengerState messenger,
  AppState state,
  String message,
  int entryId,
) {
  showUndo(
    context,
    message,
    messenger: messenger,
    onUndo: () => state.deleteEntriesById(<int>[entryId]),
  );
}
