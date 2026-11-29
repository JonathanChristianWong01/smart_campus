/// Presentation calculation. No changes to stored grades, accounts or permissions.
const academicGradePoints = <String, double>{
  'A': 4,
  'A-': 3.75,
  'B+': 3.25,
  'B': 3,
  'B-': 2.75,
  'C+': 2.25,
  'C': 2,
  'C-': 1.75,
  'D': 1,
  'E': 0,
};

class AcademicGpaResult {
  AcademicGpaResult({
    required this.credits,
    required this.qualityPoints,
    required this.usedClassIds,
    required this.replacedCount,
    required this.issues,
  });
  final int credits;
  final double qualityPoints;
  final Set<String> usedClassIds;
  final int replacedCount;
  final List<String> issues;
  double? get gpa => credits == 0 ? null : qualityPoints / credits;
}

/// Ganjil precedes Genap in the same academic year. Unknown terms aren't guessed.
int? academicTermRank(Object? term) {
  final m = RegExp(
    r'^(\d{4})\s*/\s*(\d{4})\s+(ganjil|genap)$',
    caseSensitive: false,
  ).firstMatch((term ?? '').toString().trim());
  if (m == null) return null;
  final year = int.parse(m[1]!);
  if (int.parse(m[2]!) != year + 1) return null;
  return year * 2 + (m[3]!.toLowerCase() == 'genap' ? 1 : 0);
}

class _Candidate {
  _Candidate(this.grade, this.course, this.classId, this.rank);
  final Map<String, dynamic> grade;
  final String course, classId;
  final int? rank;
}

AcademicGpaResult calculateAcademicGpa({
  required int student,
  required List<Map<String, dynamic>> grades,
  required List<Map<String, dynamic>> classes,
  required Map<String, int> creditsByCourse,
}) {
  final byId = {for (final c in classes) '${c['id']}': c};
  final grouped = <String, List<_Candidate>>{};
  final issues = <String>[];
  int replaced = 0, credits = 0;
  double points = 0;
  final used = <String>{};
  for (final g in grades.where((g) => g['student'] == student)) {
    final id = '${g['class']}';
    final c = byId[id];
    if (c == null) {
      issues.add('Kelas $id tidak tersedia dalam data yang dapat dilihat.');
      continue;
    }
    final code = (c['code'] ?? '').toString().trim();
    grouped
        .putIfAbsent(code, () => [])
        .add(_Candidate(g, code, id, academicTermRank(c['term'])));
  }
  for (final entry in grouped.entries) {
    final code = entry.key;
    final rows = entry.value;
    _Candidate? selected;
    if (rows.length == 1) {
      selected = rows.single;
    } else {
      if (rows.any((r) => r.rank == null)) {
        issues.add(
          '$code: periode pengulangan tidak dikenali; belum dihitung.',
        );
        continue;
      }
      final latest = rows.map((r) => r.rank!).reduce((a, b) => a > b ? a : b);
      final top = rows.where((r) => r.rank == latest).toList();
      if (top.length == 1) {
        selected = top.single;
      } else {
        // Same period: only a uniquely newest recorded correction can resolve ambiguity.
        final dated = top
            .map((r) => DateTime.tryParse('${r.grade['updated'] ?? ''}'))
            .toList();
        if (dated.any((d) => d == null)) {
          issues.add(
            '$code: beberapa nilai pada periode sama tanpa waktu koreksi yang jelas; belum dihitung.',
          );
          continue;
        }
        final newest = dated.cast<DateTime>().reduce(
              (a, b) => a.isAfter(b) ? a : b,
        );
        final index = dated
            .asMap()
            .entries
            .where((e) => e.value == newest)
            .toList();
        if (index.length != 1) {
          issues.add('$code: waktu koreksi nilai bertabrakan; belum dihitung.');
          continue;
        }
        selected = top[index.single.key];
      }
    }
    final sks = creditsByCourse[code];
    final letter = (selected.grade['letter'] ?? '')
        .toString()
        .trim()
        .toUpperCase()
        .replaceAll('−', '-')
        .replaceAll('–', '-');
    final weight = academicGradePoints[letter];
    final score = double.tryParse(
      '${selected.grade['score'] ?? ''}'.replaceAll(',', '.'),
    );
    if (sks == null || sks <= 0) {
      issues.add(
        '$code: SKS tidak valid/tidak ada di kurikulum; belum dihitung.',
      );
      continue;
    }
    if (weight == null ||
        score == null ||
        !score.isFinite ||
        score < 0 ||
        score > 100) {
      issues.add(
        '$code: nilai terbaru belum valid (huruf harus A/A-/B+/B/B-/C+/C/C-/D/E dan angka 0–100); belum dihitung.',
      );
      continue;
    }
    credits += sks;
    points += sks * weight;
    used.add(selected.classId);
    replaced += rows.length - 1;
  }
  return AcademicGpaResult(
    credits: credits,
    qualityPoints: points,
    usedClassIds: used,
    replacedCount: replaced,
    issues: issues,
  );
}
