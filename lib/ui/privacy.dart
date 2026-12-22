import 'package:flutter/foundation.dart';

import '../domain/money.dart';

/// Amounts hidden behind ₱•••• (the eye on Dashboard). Starts from
/// Settings › Start with amounts hidden each time the app opens.
final ValueNotifier<bool> amountsHidden = ValueNotifier<bool>(false);

/// What a hidden amount shows.
const String hiddenPeso = '₱••••';

/// [formatPeso], or ₱•••• while amounts are hidden. For screens you look
/// at; forms where you type an amount always show it.
String peso(int centavos) =>
    amountsHidden.value ? hiddenPeso : formatPeso(centavos);

/// A short chart label ("₱1.2k"), or •• while amounts are hidden.
String shortPeso(String shown) => amountsHidden.value ? '••' : shown;
