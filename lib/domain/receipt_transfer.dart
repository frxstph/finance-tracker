/// Reading bank and e-wallet transfer receipts: who the money went to, and
/// which of your accounts it came from. Pure Dart, unit tested.
library;

import 'models.dart';

/// Banks and e-wallets people send from and to. Lower case.
const List<String> knownBanks = <String>[
  'gcash', 'maya', 'paymaya', 'gotyme', 'go tyme', 'bpi', 'bdo', 'metrobank',
  'unionbank', 'landbank', 'land bank', 'rcbc', 'security bank', 'pnb',
  'chinabank', 'china bank', 'seabank', 'cimb', 'eastwest', 'psbank', 'ing',
  'tonik', 'shopeepay', 'grabpay', 'coins.ph', 'ownbank', 'komo', 'diskartech',
  'uno', 'aub', 'robinsons bank', 'maybank', 'bank of commerce', 'ctbc',
];

/// A transfer to someone, read from a receipt.
class TransferInfo {
  const TransferInfo({this.recipient, this.recipientBank});

  /// "Maria Santos", or as the receipt hides it ("JU…N S.").
  final String? recipient;

  /// The bank or e-wallet it went to, as on the receipt ("GoTyme").
  final String? recipientBank;
}

bool _hasWord(String text, String word) =>
    RegExp('(^|[^a-z0-9])${RegExp.escape(word)}([^a-z0-9]|\$)').hasMatch(text);

String? _bankIn(String lower) {
  for (final b in knownBanks) {
    if (_hasWord(lower, b)) return b;
  }
  return null;
}

/// A line that is only a bank or wallet name (maybe with a mark or two).
bool _isBankLine(String lower) {
  final b = _bankIn(lower);
  if (b == null) return false;
  final rest = lower.replaceAll(b, '').replaceAll(RegExp(r'[^a-z]'), '');
  return rest.length <= 4;
}

final RegExp _toLabel = RegExp(
  r'^(transfer(red)? to|send(ing)? to|sent to|recipient|receiver|'
  r'beneficiary|account name|to)\b\s*:?\s*(.*)$',
  caseSensitive: false,
);

final RegExp _transferWords = RegExp(
  r'transfer(red)? to|transfer successful|send money|sent to|express send|'
  r'instapay|pesonet|fund transfer|you sent|money sent|recipient|beneficiary',
  caseSensitive: false,
);

String _cleanName(String s) {
  var t = s.trim().replaceAll(RegExp(r'[•●·]+'), '…');
  t = t.replaceAll(RegExp(r'\s+'), ' ');
  if (t == t.toUpperCase() && t.contains(RegExp(r'[A-Z]'))) {
    t = t
        .split(' ')
        .map((w) => w.length <= 2 || w.contains('…')
            ? w
            : w[0] + w.substring(1).toLowerCase())
        .join(' ');
  }
  return t;
}

/// Reads like a person's or business's name: mostly letters, a few words,
/// not a bank, not a label.
bool _looksLikeName(String line) {
  final t = line.trim();
  if (t.length < 3 || t.length > 40) return false;
  final letters = RegExp(r'[A-Za-z]').allMatches(t).length;
  final digits = RegExp(r'\d').allMatches(t).length;
  if (letters < 3 || digits > 2) return false;
  final lower = t.toLowerCase();
  if (_isBankLine(lower)) return false;
  if (RegExp(r'^(transfer|amount|fee|date|time|reference|ref|account|'
          r'confirmation|sent via|transaction|total|php|from|to)\b')
      .hasMatch(lower)) {
    return false;
  }
  return true;
}

/// A transfer to a person or account, or null when the receipt doesn't
/// read like one (a store receipt, a bill payment).
TransferInfo? findTransfer(List<String> lines) {
  final all = lines.join('\n');
  if (!_transferWords.hasMatch(all)) return null;
  String? name;
  String? bank;
  for (var i = 0; i < lines.length && name == null; i++) {
    final m = _toLabel.firstMatch(lines[i].trim());
    if (m == null) continue;
    final inline = (m.group(m.groupCount) ?? '').trim();
    final candidates = <String>[
      if (inline.isNotEmpty) inline,
      for (var j = i + 1; j < lines.length && j <= i + 4; j++) lines[j],
    ];
    for (final c in candidates) {
      final lower = c.toLowerCase();
      if (bank == null && _isBankLine(lower)) {
        bank = c.trim().replaceAll(RegExp(r'[^A-Za-z .]'), '').trim();
        continue;
      }
      if (_looksLikeName(c)) {
        name = _cleanName(c);
        break;
      }
    }
  }
  if (name == null && bank == null) return null;
  return TransferInfo(recipient: name, recipientBank: bank);
}

/// Lines that say where the money came from ("Sent via BPI", "Paid with
/// GCash", "Transfer from" and the line under it). Lower case.
List<String> sourceLines(List<String> lines) {
  final out = <String>[];
  for (var i = 0; i < lines.length; i++) {
    final lower = lines[i].toLowerCase().trim();
    if (RegExp(r'(sent|paid|pay|transferred) (via|with|using|from)|'
            r'payment method|paid:|mode of payment|source account|'
            r'from account|debit(ed)? from')
        .hasMatch(lower)) {
      out.add(lower);
      if (i + 1 < lines.length) out.add(lines[i + 1].toLowerCase().trim());
    } else if (RegExp(r'^(transfer )?from\b').hasMatch(lower)) {
      out.add(lower);
      if (i + 1 < lines.length) out.add(lines[i + 1].toLowerCase().trim());
    }
  }
  return out;
}

/// The words that identify an account ("BPI Savings" → bpi).
String? _accountKey(String name) {
  for (final w in name.toLowerCase().split(RegExp(r'[^a-z0-9]+'))) {
    if (w.length >= 2 && w != 'my' && w != 'the') return w;
  }
  return null;
}

/// Which of [accounts] paid, read from the receipt, and the line that says
/// so (for the "Sent via BPI" tag). Looks at the "via / from / paid with"
/// lines first; else an account named once anywhere on the receipt that
/// isn't where the money went. Null when it can't tell (then the app uses
/// your usual account).
({int id, String hint})? matchAccount(
  List<String> lines,
  List<PayAccount> accounts, {
  TransferInfo? transfer,
}) {
  final keyed = <(int, String)>[
    for (final a in accounts)
      if (a.id != null && _accountKey(a.name) != null)
        (a.id!, _accountKey(a.name)!),
  ];
  if (keyed.isEmpty) return null;
  final source = sourceLines(lines);
  for (final s in source) {
    for (final (id, key) in keyed) {
      if (_hasWord(s, key)) {
        final shown = lines.firstWhere((l) => l.toLowerCase().trim() == s,
            orElse: () => '');
        final hint = shown.isNotEmpty && shown.length <= 26 &&
                !RegExp(r'\d{4}').hasMatch(shown)
            ? _cleanName(shown)
            : 'From the receipt';
        return (id: id, hint: hint);
      }
    }
  }
  final text = lines.join('\n').toLowerCase();
  final to = transfer?.recipientBank?.toLowerCase();
  final found = <int>[
    for (final (id, key) in keyed)
      if (_hasWord(text, key) && (to == null || !_hasWord(to, key))) id,
  ];
  return found.length == 1
      ? (id: found.single, hint: 'From the receipt')
      : null;
}

/// The account [transfer] went into, when it's one of yours (GoTyme on the
/// receipt and a GoTyme account here).
int? matchToAccount(TransferInfo? transfer, List<PayAccount> accounts) {
  final to = transfer?.recipientBank?.toLowerCase();
  if (to == null) return null;
  for (final a in accounts) {
    final key = _accountKey(a.name);
    if (a.id != null && key != null && _hasWord(to.replaceAll(' ', ''), key)) {
      return a.id;
    }
  }
  return null;
}
