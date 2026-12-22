import 'models.dart';

/// A spend you make often, offered as a one-tap "Again?" chip.
class RecentSpend {
  const RecentSpend({
    required this.note,
    required this.amount,
    required this.type,
    this.accountId,
  });

  final String note;
  final int amount;
  final EntryType type;
  final int? accountId;
}

int _newestFirst(Entry a, Entry b) {
  final byDate = b.date.compareTo(a.date);
  return byDate != 0 ? byDate : b.createdAt.compareTo(a.createdAt);
}

/// The newest daily and one-time spends with a note, one per note (case
/// ignored), newest first, at most [limit]. Each keeps its last amount and
/// account.
List<RecentSpend> recentSpends(Iterable<Entry> entries, {int limit = 3}) {
  final spends = <Entry>[
    for (final e in entries)
      if ((e.type == EntryType.daily || e.type == EntryType.oneTime) &&
          e.note.trim().isNotEmpty &&
          e.amount > 0)
        e,
  ]..sort(_newestFirst);
  final seen = <String>{};
  final out = <RecentSpend>[];
  for (final e in spends) {
    final key = e.note.trim().toLowerCase();
    if (!seen.add(key)) continue;
    out.add(RecentSpend(
      note: e.note.trim(),
      amount: e.amount,
      type: e.type,
      accountId: e.accountId,
    ));
    if (out.length == limit) break;
  }
  return out;
}

/// The account used on the newest entry of [type], when it still exists
/// ([accountIds]); null means Cash (or nothing to go on).
int? usualAccount(
  Iterable<Entry> entries,
  EntryType type,
  Set<int> accountIds,
) {
  Entry? newest;
  for (final e in entries) {
    if (e.type != type) continue;
    if (newest == null || _newestFirst(e, newest) < 0) newest = e;
  }
  final id = newest?.accountId;
  return id != null && accountIds.contains(id) ? id : null;
}
