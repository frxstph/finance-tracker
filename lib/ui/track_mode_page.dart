import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_prefs.dart';
import 'theme.dart';
import 'widgets/coin_pal.dart';

/// "How do you want to keep track?": just count your money now and then,
/// or log every spend. Asked on the first start; also in Settings.
Future<void> showTrackModePage(BuildContext context) {
  return Navigator.of(context).push(MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => const _TrackModePage(),
  ));
}

class _TrackModePage extends StatefulWidget {
  const _TrackModePage();

  @override
  State<_TrackModePage> createState() => _TrackModePageState();
}

class _TrackModePageState extends State<_TrackModePage> {
  late bool _count = PrefsScope.read(context).modeAsked
      ? PrefsScope.read(context).countMode
      : true;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
                children: <Widget>[
                  const Center(child: CoinPal(size: 96)),
                  const SizedBox(height: 10),
                  Text('How do you want to keep track?',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall),
                  const SizedBox(height: 8),
                  Text('Either way you see if you’ll make it to payday.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: scheme.onSurfaceVariant)),
                  const SizedBox(height: 22),
                  _ModeTile(
                    icon: Icons.savings_outlined,
                    title: 'Just count my money',
                    text: 'Once or twice a week, type what’s in your wallet '
                        'and apps. The app works out what you spent.',
                    selected: _count,
                    onTap: () => setState(() => _count = true),
                  ),
                  const SizedBox(height: 12),
                  _ModeTile(
                    icon: Icons.receipt_long_outlined,
                    title: 'Log every spend',
                    text: 'Scan or type each one. Most exact, takes a little '
                        'more time.',
                    selected: !_count,
                    onTap: () => setState(() => _count = false),
                  ),
                  const SizedBox(height: 14),
                  Text('You can switch any time in Settings.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: SizedBox(
                width: double.infinity,
                height: 54,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: scheme.onSurface,
                    foregroundColor: scheme.surface,
                  ),
                  onPressed: () async {
                    HapticFeedback.selectionClick();
                    await PrefsScope.read(context).setCountMode(_count);
                    if (context.mounted) Navigator.of(context).pop();
                  },
                  child: const Text(
                    'Continue',
                    style: TextStyle(
                      fontFamily: displayFont,
                      fontFamilyFallback: fontFallback,
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeTile extends StatelessWidget {
  const _ModeTile({
    required this.icon,
    required this.title,
    required this.text,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String text;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: selected ? scheme.secondaryContainer : scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: selected ? scheme.primary : scheme.outlineVariant,
                  width: selected ? 2 : 1,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: selected ? scheme.surface : scheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(icon, color: scheme.primary),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(title, style: theme.textTheme.titleMedium?.copyWith(
                            fontFamily: displayFont,
                            fontFamilyFallback: fontFallback,
                            fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        Text(text,
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(color: scheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              Positioned(
                top: -8,
                right: -8,
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    shape: BoxShape.circle,
                    border: Border.all(color: scheme.surface, width: 2),
                  ),
                  child: Icon(Icons.check, size: 15, color: scheme.onPrimary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
