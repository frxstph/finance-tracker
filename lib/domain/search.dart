/// Entries search: matches by words (name, note, type, account) or by
/// amount ("289", "2,140", "₱2140.50").
library;

/// True when [query] matches an entry with these words and [amount] in
/// centavos. An empty query matches everything.
bool entryMatches(
  String query, {
  required List<String> words,
  required int amount,
}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;

  // Amount: what's left after dropping ₱, commas and spaces is a number.
  final number = q.replaceAll(RegExp(r'[₱,\s]'), '');
  if (RegExp(r'^\d+(\.\d{0,2})?$').hasMatch(number)) {
    if (amountMatches(number, amount)) return true;
  }

  final hay = words.join(' ').toLowerCase();
  // Every word typed must be found somewhere ("grab gcash").
  for (final part in q.split(RegExp(r'\s+'))) {
    if (!hay.contains(part)) return false;
  }
  return true;
}

/// "289" matches ₱289 and ₱2,890 (as you type), "289.5" matches ₱289.50.
bool amountMatches(String typed, int amount) {
  final pesos = amount ~/ 100;
  final cents = amount % 100;
  final whole = '$pesos';
  final full = '$pesos.${cents.toString().padLeft(2, '0')}';
  if (!typed.contains('.')) return whole.startsWith(typed);
  // With a decimal point: compare as typed against the full amount.
  return full.startsWith(typed) ||
      (cents % 10 == 0 && '$pesos.${cents ~/ 10}' == typed);
}
