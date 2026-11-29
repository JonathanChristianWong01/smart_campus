/// Presentation grouping only: never merges class IDs, rosters or attendance records.
class PresensiRoomGroup {
  PresensiRoomGroup(this.key, this.label, this.classes);
  final String key;
  final String label;
  final List<Map<String, dynamic>> classes;
}

List<PresensiRoomGroup> groupPresensiByRoom(
    List<Map<String, dynamic>> classes) {
  final grouped = <String, PresensiRoomGroup>{};
  for (final c in classes) {
    final room =
    (c['room'] ?? '').toString().trim().replaceAll(RegExp(r'\s+'), ' ');
    final key = room.toLowerCase();
    final group = grouped.putIfAbsent(
        key,
            () => PresensiRoomGroup(
            key, room.isEmpty ? 'Ruang belum diisi' : 'Ruang $room', []));
    group.classes.add(c);
  }
  final result = grouped.values.toList()
    ..sort((a, b) {
      if (a.key.isEmpty) return b.key.isEmpty ? 0 : 1;
      if (b.key.isEmpty) return -1;
      return a.key.compareTo(b.key);
    });
  for (final group in result) {
    group.classes.sort((a, b) {
      final day = ((a['day'] as num?) ?? 0).compareTo((b['day'] as num?) ?? 0);
      if (day != 0) return day;
      final time = '${a['start'] ?? ''}'.compareTo('${b['start'] ?? ''}');
      return time != 0 ? time : '${a['id']}'.compareTo('${b['id']}');
    });
  }
  return result;
}
