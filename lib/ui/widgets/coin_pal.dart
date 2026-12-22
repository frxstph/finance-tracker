import 'package:flutter/material.dart';

/// Coin pal's faces.
enum CoinPalMood { happy, wink, yay }

/// The app's mascot, peeking out of a pocket. Decoration only: screen
/// readers skip it.
class CoinPal extends StatelessWidget {
  const CoinPal({super.key, this.size = 96, this.mood = CoinPalMood.happy});

  final double size;
  final CoinPalMood mood;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/mascot/coin_pal_${mood.name}.png',
      width: size,
      height: size,
      excludeFromSemantics: true,
      filterQuality: FilterQuality.medium,
    );
  }
}
