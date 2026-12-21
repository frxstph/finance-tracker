import 'package:finance_tracker/domain/search.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const jollibee = <String>['Jollibee', 'lunch', 'Daily', 'GCash'];

  test('empty search matches everything', () {
    expect(entryMatches('', words: jollibee, amount: 28900), isTrue);
    expect(entryMatches('   ', words: jollibee, amount: 28900), isTrue);
  });

  test('matches words in any case, every word must be found', () {
    expect(entryMatches('jolli', words: jollibee, amount: 28900), isTrue);
    expect(entryMatches('GCASH', words: jollibee, amount: 28900), isTrue);
    expect(entryMatches('jollibee gcash', words: jollibee, amount: 28900),
        isTrue);
    expect(entryMatches('jollibee maya', words: jollibee, amount: 28900),
        isFalse);
    expect(entryMatches('meralco', words: jollibee, amount: 28900), isFalse);
  });

  test('matches amounts with or without peso sign and commas', () {
    expect(entryMatches('289', words: jollibee, amount: 28900), isTrue);
    expect(entryMatches('₱289', words: jollibee, amount: 28900), isTrue);
    expect(entryMatches('2,140', words: const <String>['Meralco'], amount: 214000),
        isTrue);
    expect(entryMatches('500', words: jollibee, amount: 28900), isFalse);
  });

  test('amounts match as you type, decimals exactly', () {
    expect(amountMatches('28', 28900), isTrue); // ₱289 as you type
    expect(amountMatches('289', 289000), isTrue); // ₱2,890 as you type
    expect(amountMatches('289.5', 28950), isTrue);
    expect(amountMatches('289.50', 28950), isTrue);
    expect(amountMatches('289.5', 28900), isFalse);
    expect(amountMatches('289.00', 28900), isTrue);
  });
}
