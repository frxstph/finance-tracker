import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';

/// Number keys that press down like keyboard keycaps (v1.27). Types into
/// [controller]: digits, ".", "00", and + − × for quick sums, which the
/// amount parser already understands. ⌫ deletes one; hold it to clear.
class KeycapPad extends StatelessWidget {
  const KeycapPad({super.key, required this.controller, this.onChanged});

  final TextEditingController controller;
  final VoidCallback? onChanged;

  static const List<String> _keys = <String>[
    '1', '2', '3', '⌫', //
    '4', '5', '6', '+',
    '7', '8', '9', '−',
    '.', '0', '00', '×',
  ];

  void _press(String k) {
    var t = controller.text;
    if (k == '⌫') {
      if (t.isNotEmpty) t = t.substring(0, t.length - 1);
    } else {
      // "−" shows as a true minus but the parser reads "-".
      final ch = k == '−' ? '-' : k;
      final isOp = '+-×'.contains(ch);
      if (isOp && (t.isEmpty || '+-×*/÷.'.contains(t[t.length - 1]))) return;
      if (ch == '.') {
        final lastNumber = t.split(RegExp(r'[+\-×*/÷]')).last;
        if (lastNumber.contains('.')) return;
        if (lastNumber.isEmpty) t += '0';
      }
      if (RegExp(r'^\d$|^00$').hasMatch(ch)) {
        final lastNumber = t.split(RegExp(r'[+\-×*/÷]')).last;
        final dot = lastNumber.indexOf('.');
        if (dot >= 0 && lastNumber.length - dot - 1 + ch.length > 2) return;
        if (lastNumber == '0' && dot < 0) t = t.substring(0, t.length - 1);
        if (ch == '00' && lastNumber.isEmpty) return;
      }
      if (t.length >= 24) return;
      t += ch;
    }
    controller.value = TextEditingValue(
      text: t,
      selection: TextSelection.collapsed(offset: t.length),
    );
    onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Column(
        children: <Widget>[
          for (var r = 0; r < 4; r++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: <Widget>[
                  for (var c = 0; c < 4; c++) ...<Widget>[
                    if (c > 0) const SizedBox(width: 8),
                    Expanded(
                      child: _Keycap(
                        label: _keys[r * 4 + c],
                        isOp: c == 3,
                        onTap: () => _press(_keys[r * 4 + c]),
                        onLongPress: _keys[r * 4 + c] == '⌫'
                            ? () {
                                controller.clear();
                                onChanged?.call();
                              }
                            : null,
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Keycap extends StatefulWidget {
  const _Keycap({
    required this.label,
    required this.isOp,
    required this.onTap,
    this.onLongPress,
  });

  final String label;
  final bool isOp;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  State<_Keycap> createState() => _KeycapState();
}

class _KeycapState extends State<_Keycap> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final face = widget.isOp
        ? scheme.surfaceContainerHigh
        : scheme.surfaceContainerLowest;
    final edge = dark ? const Color(0xFF0E0D0C) : const Color(0xFFD9D3C7);
    final reduce = MediaQuery.of(context).disableAnimations;
    final isBack = widget.label == '⌫';
    return Semantics(
      button: true,
      label: isBack
          ? 'Delete. Hold to clear'
          : widget.label == '−'
              ? 'Minus'
              : widget.label == '×'
                  ? 'Times'
                  : widget.label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onTap();
        },
        onLongPress: widget.onLongPress == null
            ? null
            : () {
                HapticFeedback.mediumImpact();
                _set(false);
                widget.onLongPress!();
              },
        child: AnimatedContainer(
          duration: reduce ? Duration.zero : const Duration(milliseconds: 60),
          curve: Curves.easeOut,
          height: 52,
          transform: Matrix4.translationValues(0, _down ? 4 : 0, 0),
          decoration: BoxDecoration(
            color: _down ? scheme.surfaceContainerHigh : face,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: scheme.outlineVariant),
            boxShadow: <BoxShadow>[
              if (!_down)
                BoxShadow(color: edge, offset: const Offset(0, 4)),
            ],
          ),
          alignment: Alignment.center,
          child: isBack
              ? Icon(Icons.backspace_outlined,
                  size: 22, color: scheme.onSurface)
              : Text(
                  widget.label,
                  style: TextStyle(
                    fontFamily: displayFont,
                    fontFamilyFallback: fontFallback,
                    fontSize: widget.isOp ? 24 : 24,
                    fontWeight: FontWeight.w600,
                    color: widget.isOp ? scheme.primary : scheme.onSurface,
                  ),
                ),
        ),
      ),
    );
  }
}
