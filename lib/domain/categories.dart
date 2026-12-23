/// Expense categories for the Income statement, named the accounting way
/// ("Food expense"), and how one is picked from a store or bill name.
/// Pure Dart, unit tested.
library;

enum ExpenseCategory {
  food('food', 'Food'),
  rent('rent', 'Rent'),
  utilities('utilities', 'Utilities'),
  communication('communication', 'Communication'),
  transportation('transportation', 'Transportation'),
  education('education', 'Education and kids'),
  medical('medical', 'Medical'),
  household('household', 'Household and personal'),
  recreation('recreation', 'Recreation'),
  misc('misc', 'Miscellaneous');

  const ExpenseCategory(this.dbValue, this.label);

  final String dbValue;

  /// Short name for chips ("Food").
  final String label;

  /// Its line in the Income statement ("Food expense").
  String get accountName => '$label expense';

  static ExpenseCategory? fromDb(String? value) {
    if (value == null) return null;
    for (final c in ExpenseCategory.values) {
      if (c.dbValue == value) return c;
    }
    return null;
  }
}

/// Words that point to a category, checked as whole words in the store or
/// bill name (lower case). First match wins, in this order.
const Map<ExpenseCategory, List<String>> categoryWords =
    <ExpenseCategory, List<String>>{
  ExpenseCategory.rent: <String>['rent', 'upa', 'renta', 'boarding', 'dorm',
      'apartment', 'condo dues', 'association dues'],
  ExpenseCategory.utilities: <String>['meralco', 'electric', 'electricity',
      'kuryente', 'maynilad', 'manila water', 'water', 'tubig', 'gas tank',
      'lpg', 'solane', 'petron gasul', 'veco', 'primewater'],
  ExpenseCategory.communication: <String>['globe', 'smart', 'tm', 'dito',
      'pldt', 'converge', 'sky fiber', 'internet', 'wifi', 'load', 'gomo',
      'postpaid', 'cignal', 'starlink'],
  ExpenseCategory.transportation: <String>['grab', 'angkas', 'joyride',
      'move it', 'jeep', 'jeepney', 'tricycle', 'trike', 'bus', 'mrt', 'lrt',
      'beep', 'taxi', 'fare', 'pamasahe', 'gas', 'gasoline', 'diesel',
      'petron', 'shell', 'caltex', 'seaoil', 'toll', 'autosweep', 'easytrip',
      'parking', 'indrive', 'lalamove'],
  ExpenseCategory.medical: <String>['mercury', 'mercury drug', 'watsons',
      'southstar', 'rose pharmacy', 'generika', 'tgp', 'the generics',
      'pharmacy', 'botika', 'drug', 'clinic', 'hospital', 'doctor',
      'dentist', 'dental', 'checkup', 'laboratory', 'lab', 'medicine',
      'gamot', 'vitamins', 'philhealth', 'optical', 'hmo'],
  ExpenseCategory.education: <String>['school', 'tuition', 'paaralan',
      'baon', 'allowance', 'books', 'book', 'school supplies', 'national book',
      'uniform', 'diaper', 'diapers', 'milk', 'formula', 'gatas', 'kids',
      'baby', 'daycare', 'tutor', 'field trip'],
  ExpenseCategory.recreation: <String>['netflix', 'spotify', 'youtube',
      'disney', 'cinema', 'movie', 'sinehan', 'games', 'game', 'steam',
      'playstation', 'mobile legends', 'diamonds', 'gcash play', 'resort',
      'swimming', 'travel', 'hotel', 'concert', 'gym', 'arcade', 'timezone'],
  ExpenseCategory.household: <String>['shopee', 'lazada', 'ace hardware',
      'hardware', 'wilcon', 'handyman', 'laundry', 'detergent', 'soap',
      'sabon', 'shampoo', 'toiletries', 'haircut', 'salon', 'barber',
      'clothes', 'damit', 'shoes', 'penshoppe', 'uniqlo', 'h&m', 'bench',
      'furniture', 'appliance', 'repair', 'tide', 'surf', 'downy'],
  ExpenseCategory.food: <String>['jollibee', 'mcdo', 'mcdonald',
      "mcdonald's", 'chowking', 'mang inasal', 'greenwich', 'kfc', 'shakeys',
      "shakey's", 'pizza', 'burger', 'starbucks', 'coffee', 'kape', 'cafe',
      'milk tea', 'tea', 'bakery', 'panaderya', 'bread', 'tinapay', 'lunch',
      'dinner', 'breakfast', 'merienda', 'food', 'pagkain', 'ulam', 'rice',
      'bigas', 'carinderia', 'karinderya', 'grocery', 'groceries',
      'palengke', 'market', 'puregold', 'savemore', 'sm supermarket',
      'sm hypermarket', 'robinsons supermarket', 'waltermart', 'alfamart',
      '7-eleven', '7 eleven', 'seven eleven', 'ministop', 'lawson',
      'family mart', 'familymart', 'sari-sari', 'sari sari', 'foodpanda',
      'grabfood', 'meat', 'fish', 'isda', 'chicken', 'manok', 'vegetables',
      'gulay', 'fruits', 'snacks', 'water refill', 'ice cream'],
};

/// The key a store or note is remembered by: lower case, single spaces.
String categoryKey(String text) =>
    text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

bool _hasPhrase(String text, String phrase) => RegExp(
      '(^|[^a-z0-9])${RegExp.escape(phrase)}([^a-z0-9]|\$)',
    ).hasMatch(text);

/// The category for [text] (a store, note or bill name): what you picked
/// for it before ([memory], by [categoryKey]), else the first matching
/// word in [categoryWords], else null.
ExpenseCategory? guessCategory(String text, [Map<String, String> memory = const {}]) {
  final key = categoryKey(text);
  if (key.isEmpty) return null;
  final remembered = ExpenseCategory.fromDb(memory[key]);
  if (remembered != null) return remembered;
  for (final entry in categoryWords.entries) {
    for (final w in entry.value) {
      if (_hasPhrase(key, w)) return entry.key;
    }
  }
  return null;
}
