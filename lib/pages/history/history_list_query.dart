import 'package:kazumi/modules/history/history_module.dart';

class HistoryDateGroup {
  HistoryDateGroup._(this.date, this.entries);

  final DateTime date;
  final List<History> entries;

  String label(DateTime now) {
    final localNow = now.toLocal();
    final today = DateTime(localNow.year, localNow.month, localNow.day);
    if (date == today) return 'Today';
    if (date == DateTime(today.year, today.month, today.day - 1))
      return 'Yesterday';
    final prefix = date.year == today.year ? '' : '${date.year} ';
    return '$prefix${date.day}/${date.month}';
  }
}

List<HistoryDateGroup> groupHistoryEntries(
  Iterable<History> entries, {
  String query = '',
}) {
  final keyword = query.trim().toLowerCase();
  final filtered = entries.where((entry) {
    final item = entry.bangumiItem;
    return keyword.isEmpty ||
        [
          item.name,
          item.nameCn,
          ...item.alias,
        ].any((value) => value.toLowerCase().contains(keyword));
  }).toList()..sort((a, b) => b.lastWatchTime.compareTo(a.lastWatchTime));

  final groups = <HistoryDateGroup>[];
  for (final entry in filtered) {
    final localTime = entry.lastWatchTime.toLocal();
    final date = DateTime(localTime.year, localTime.month, localTime.day);
    if (groups.isEmpty || groups.last.date != date) {
      groups.add(HistoryDateGroup._(date, []));
    }
    groups.last.entries.add(entry);
  }
  return groups;
}
