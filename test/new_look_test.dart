import 'package:finance_tracker/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('shadows off keeps the usual cards', () {
    final theme = buildTheme(Brightness.light);
    expect(theme.cardTheme.elevation, isNull);
  });

  test('soft and strong shadows lift white cards', () {
    final soft = buildTheme(Brightness.light, shadows: 1);
    final strong = buildTheme(Brightness.light, shadows: 2);
    expect(soft.cardTheme.elevation, 3);
    expect(strong.cardTheme.elevation, 8);
    expect(soft.cardTheme.color, soft.colorScheme.surfaceContainerLowest);
  });
}
