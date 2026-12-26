import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../domain/models.dart';
import '../domain/money.dart';

/// Calm green seed for Material 3 color schemes.
const Color seedColor = Color(0xFF2E7D5B);

/// App version shown in settings. Keep in sync with pubspec.yaml.
const String appVersion = '1.33.2';

/// Bundled fonts (see pubspec.yaml). Outfit for big numbers and titles,
/// Inter for the rest. InterExt is the fallback that carries ₱.
const String displayFont = 'Outfit';
const String bodyFont = 'Inter';
const List<String> fontFallback = <String>['InterExt'];

/// The look (v1.27): warm ivory page, white cards with thin borders, one
/// green accent, near-black ink. Based on the playful premium mockup.
ColorScheme appColorScheme(Brightness brightness) {
  final base =
      ColorScheme.fromSeed(seedColor: seedColor, brightness: brightness);
  if (brightness == Brightness.dark) {
    return base.copyWith(
      primary: const Color(0xFF7FD6A0),
      onPrimary: const Color(0xFF0B2A1A),
      primaryContainer: const Color(0xFF1E4A33),
      onPrimaryContainer: const Color(0xFFCDEFD9),
      secondaryContainer: const Color(0xFF24443A),
      onSecondaryContainer: const Color(0xFFCDEFD9),
      surface: const Color(0xFF161513),
      onSurface: const Color(0xFFEDEAE3),
      onSurfaceVariant: const Color(0xFFB5AFA4),
      surfaceContainerLowest: const Color(0xFF1E1D1A),
      surfaceContainerLow: const Color(0xFF1E1D1A),
      surfaceContainer: const Color(0xFF1E1D1A),
      surfaceContainerHigh: const Color(0xFF2B2A26),
      surfaceContainerHighest: const Color(0xFF34322E),
      outline: const Color(0xFF6F6A61),
      outlineVariant: const Color(0xFF34322E),
      inverseSurface: const Color(0xFFEDEAE3),
      onInverseSurface: const Color(0xFF1F1E1B),
      surfaceTint: Colors.transparent,
    );
  }
  return base.copyWith(
    primary: const Color(0xFF1F6B45),
    onPrimary: Colors.white,
    primaryContainer: const Color(0xFFE3EEE6),
    onPrimaryContainer: const Color(0xFF0F3D26),
    secondaryContainer: const Color(0xFFE3EEE6),
    onSecondaryContainer: const Color(0xFF0F3D26),
    surface: const Color(0xFFF6F4EF),
    onSurface: const Color(0xFF1F1E1B),
    onSurfaceVariant: const Color(0xFF6B665C),
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: Colors.white,
    surfaceContainer: Colors.white,
    surfaceContainerHigh: const Color(0xFFF1EEE7),
    surfaceContainerHighest: const Color(0xFFEBE7DE),
    outline: const Color(0xFFA39C90),
    outlineVariant: const Color(0xFFE6E1D8),
    inverseSurface: const Color(0xFF1F1E1B),
    onInverseSurface: const Color(0xFFF6F4EF),
    surfaceTint: Colors.transparent,
  );
}

ThemeData buildTheme(Brightness brightness) {
  final scheme = appColorScheme(brightness);
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: bodyFont,
    fontFamilyFallback: fontFallback,
  );
  TextStyle? display(TextStyle? t) => t?.copyWith(
        fontFamily: displayFont,
        fontFamilyFallback: fontFallback,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
      );
  final text = base.textTheme.copyWith(
    displayLarge: display(base.textTheme.displayLarge),
    displayMedium: display(base.textTheme.displayMedium),
    displaySmall: display(base.textTheme.displaySmall),
    headlineLarge: display(base.textTheme.headlineLarge),
    headlineMedium: display(base.textTheme.headlineMedium),
    headlineSmall: display(base.textTheme.headlineSmall),
    titleLarge: display(base.textTheme.titleLarge),
    titleMedium:
        base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
  );
  const stadium = StadiumBorder();
  final border = BorderSide(color: scheme.outlineVariant);
  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: scheme.surface,
    cardTheme: CardThemeData(
      color: scheme.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: border,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: text.titleLarge?.copyWith(
        fontSize: 22,
        color: scheme.onSurface,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      indicatorColor: scheme.primaryContainer,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontFamily: bodyFont,
          fontFamilyFallback: fontFallback,
          fontSize: 12,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w500,
          color: states.contains(WidgetState.selected)
              ? scheme.onSurface
              : scheme.onSurfaceVariant,
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: stadium,
        minimumSize: const Size(64, 44),
        textStyle: const TextStyle(
          fontFamily: bodyFont,
          fontWeight: FontWeight.w600,
          fontSize: 15,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: stadium,
        side: BorderSide(color: scheme.outline.withValues(alpha: 0.6)),
        minimumSize: const Size(64, 44),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        textStyle: const TextStyle(
          fontFamily: bodyFont,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      elevation: 2,
      highlightElevation: 4,
      shape: stadium,
      extendedTextStyle: const TextStyle(
        fontFamily: displayFont,
        fontFamilyFallback: fontFallback,
        fontWeight: FontWeight.w700,
        fontSize: 16,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerLowest,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: border,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: border,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: scheme.primary, width: 1.6),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: StadiumBorder(side: border),
      side: border,
      backgroundColor: scheme.surfaceContainerLowest,
      selectedColor: scheme.primaryContainer,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: text.headlineSmall?.copyWith(
        fontSize: 22,
        color: scheme.onSurface,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: scheme.inverseSurface,
      contentTextStyle: TextStyle(
        fontFamily: bodyFont,
        fontFamilyFallback: fontFallback,
        color: scheme.onInverseSurface,
        fontSize: 14,
      ),
      actionTextColor: brightness == Brightness.dark
          ? const Color(0xFF1F6B45)
          : const Color(0xFFA8E6C1),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant),
    // The same 16 on both sides (Material's default is 24 on the right), so
    // rows end where the cards and texts around them do.
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: 16),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: scheme.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}

/// Space around every card on a page: 16 at the sides and 12 above, so they
/// all line up with the same gap. Pages that use it have no side padding.
const EdgeInsets cardMargin = EdgeInsets.fromLTRB(16, 12, 16, 0);

/// Tabular figures so amounts line up in lists.
const List<FontFeature> tabularFigures = <FontFeature>[
  FontFeature.tabularFigures(),
];

/// Green used for income amounts.
Color incomeColor(BuildContext context) {
  return Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFF7FD6A0)
      : const Color(0xFF1B7A43);
}

/// Lists use one rule: money in is green with "+", money out is red with
/// "−", nothing is muted grey. Balances use [balanceColor].
Color flowColor(BuildContext context, int signedAmount) {
  if (signedAmount > 0) return incomeColor(context);
  if (signedAmount < 0) return debtColor(context);
  return Theme.of(context).colorScheme.onSurfaceVariant;
}

/// A balance (cash at a point in time): dark text, red only when below 0.
Color balanceColor(BuildContext context, int amount) => amount < 0
    ? debtColor(context)
    : Theme.of(context).colorScheme.onSurface;

/// "+₱1,250", "−₱300" (true minus sign), "₱0".
String signedPeso(int amount) {
  if (amount > 0) return '+${formatPeso(amount)}';
  if (amount < 0) return '−${formatPeso(-amount)}';
  return formatPeso(0);
}

/// Orange for bills still to pay.
Color billsColor(BuildContext context) {
  return Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFFFFB066)
      : const Color(0xFFB85C00);
}

/// Red for debt and negative amounts.
Color debtColor(BuildContext context) => Theme.of(context).colorScheme.error;

IconData iconForType(EntryType type) {
  switch (type) {
    case EntryType.income:
      return Icons.arrow_downward;
    case EntryType.bill:
      return Icons.receipt_long;
    case EntryType.oneTime:
      return Icons.shopping_bag_outlined;
    case EntryType.daily:
      return Icons.local_cafe_outlined;
    case EntryType.loanPayment:
      return Icons.account_balance_outlined;
    case EntryType.loanReceived:
      return Icons.call_received;
    case EntryType.adjustIn:
    case EntryType.adjustOut:
      return Icons.tune;
    case EntryType.transfer:
      return Icons.swap_horiz;
    case EntryType.savingsTake:
    case EntryType.savingsBack:
      return Icons.savings_outlined;
    case EntryType.lent:
    case EntryType.collected:
    case EntryType.borrowed:
    case EntryType.repaid:
      return Icons.handshake_outlined;
  }
}
