import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/dates.dart';
import '../../state/app_state.dart';

/// "‹ December 2026 ⌄ ›" — changes the selected month for the whole app.
///
/// Arrows step a month; a swipe left or right on the bar does the same;
/// tapping the month opens the month picker. On another month a
/// "Back to Dec" button jumps to this month.
class MonthSwitcher extends StatelessWidget {
  const MonthSwitcher({super.key});

  static const double height = 52;

  void _step(AppState state, int by) {
    HapticFeedback.selectionClick();
    by < 0 ? state.showPreviousMonth() : state.showNextMonth();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final now = DateTime.now();
    final isThisMonth = monthKey(state.month) == monthKey(now);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v.abs() < 250) return;
        // Swipe left = next month, like turning a page.
        _step(state, v < 0 ? 1 : -1);
      },
      child: SizedBox(
        height: height,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: <Widget>[
              IconButton(
                tooltip: 'Previous month',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => _step(state, -1),
              ),
              Expanded(
                child: Align(
                  alignment: isThisMonth
                      ? Alignment.center
                      : Alignment.centerLeft,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: theme.colorScheme.onSurface,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () => showMonthPicker(context),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              monthLabel(state.month),
                              maxLines: 1,
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(Icons.expand_more,
                            size: 20,
                            color: theme.colorScheme.onSurfaceVariant),
                      ],
                    ),
                  ),
                ),
              ),
              if (!isThisMonth)
                FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    state.showThisMonth();
                  },
                  child: Text('Back to ${shortMonthName(now)}'),
                ),
              IconButton(
                tooltip: 'Next month',
                icon: const Icon(Icons.chevron_right),
                onPressed: () => _step(state, 1),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Dec" for [d].
String shortMonthName(DateTime d) => monthLabel(d).substring(0, 3);

/// Month picker: a year with its twelve months. Months with entries are
/// dark, months without are grey; the selected month is filled.
Future<void> showMonthPicker(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => const _MonthPickerSheet(),
  );
}

class _MonthPickerSheet extends StatefulWidget {
  const _MonthPickerSheet();

  @override
  State<_MonthPickerSheet> createState() => _MonthPickerSheetState();
}

class _MonthPickerSheetState extends State<_MonthPickerSheet> {
  late int _year;

  @override
  void initState() {
    super.initState();
    _year = AppScope.read(context).month.year;
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final withEntries = state.monthsWithEntries;
    final selected = monthKey(state.month);
    final now = DateTime.now();
    final thisMonth = monthKey(now);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text('Pick a month', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              IconButton(
                tooltip: 'Previous year',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(() => _year--),
              ),
              Expanded(
                child: Text(
                  '$_year',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Next year',
                icon: const Icon(Icons.chevron_right),
                onPressed: () => setState(() => _year++),
              ),
            ],
          ),
          const SizedBox(height: 4),
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.9,
            children: <Widget>[
              for (var m = 1; m <= 12; m++)
                _monthCell(
                  context,
                  DateTime(_year, m),
                  isSelected: monthKey(DateTime(_year, m)) == selected,
                  isNow: monthKey(DateTime(_year, m)) == thisMonth,
                  hasEntries: withEntries.contains(monthKey(DateTime(_year, m))),
                  scheme: scheme,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Grey months have no entries yet.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                onPressed: () {
                  state.showThisMonth();
                  Navigator.of(context).pop();
                },
                child: const Text('This month'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _monthCell(
    BuildContext context,
    DateTime m, {
    required bool isSelected,
    required bool isNow,
    required bool hasEntries,
    required ColorScheme scheme,
  }) {
    final label = shortMonthName(m);
    final Color fg = isSelected
        ? scheme.onPrimary
        : (hasEntries || isNow ? scheme.onSurface : scheme.outline);
    return Material(
      color: isSelected ? scheme.primary : Colors.transparent,
      shape: StadiumBorder(
        side: isNow && !isSelected
            ? BorderSide(color: scheme.primary)
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          AppScope.read(context).showMonth(m);
          Navigator.of(context).pop();
        },
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 16,
              color: fg,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }
}
