import 'package:flutter/material.dart';

/// Opens a bottom sheet. Every sheet in the app goes through here, because
/// Android draws the app behind the phone's own buttons and
/// `showModalBottomSheet` does nothing about the bottom (its `useSafeArea`
/// covers only the top and sides). This keeps the content above those
/// buttons, and above the keyboard while it's open.
Future<T?> showAppSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
      child: SafeArea(top: false, child: builder(sheetContext)),
    ),
  );
}
