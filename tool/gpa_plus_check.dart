import '../lib/utils/academic_gpa.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

AcademicGpaResult result(
    List<String> letters, {
      List<int>? sks,
      List<String>? codes,
      List<String>? terms,
    }) => calculateAcademicGpa(
  student: 1,
  grades: [
    for (var i = 0; i < letters.length; i++)
      {'class': 'c$i', 'student': 1, 'letter': letters[i], 'score': 80},
  ],
  classes: [
    for (var i = 0; i < letters.length; i++)
      {
        'id': 'c$i',
        'code': codes?[i] ?? 'MK$i',
        'term': terms?[i] ?? '2026/2027 Ganjil',
      },
  ],
  creditsByCourse: {
    for (var i = 0; i < letters.length; i++)
      (codes?[i] ?? 'MK$i'): (sks?[i] ?? 3),
  },
);
final gpaPlusCases = <String, void Function()>{
  for (final e in <String, double>{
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
  }.entries)
    'bobot ${e.key} = ${e.value}': () {
      final r = result([e.key]);
      check(
        r.gpa == e.value && r.credits == 3 && r.issues.isEmpty,
        'Bobot salah: ${e.key}',
      );
    },
  'B+ tersimpan dihitung tanpa migrasi': () {
    final r = result(['B+']);
    check(
      r.usedClassIds.contains('c0') && r.issues.isEmpty && r.gpa == 3.25,
      'B+ tidak dihitung',
    );
  },
  'berbobot SKS bukan rerata biasa': () {
    final r = result(['A-', 'B+'], sks: [3, 2]);
    check(r.gpa == 3.55 && r.credits == 5, 'Harus (3*3.75+2*3.25)/5 = 3.55');
  },
  'contoh lama A3 + D2 tetap 2.80': () {
    check(result(['A', 'D'], sks: [3, 2]).gpa == 2.8, 'Regresi bobot lama');
  },
  'huruf kecil spasi dan minus unicode': () {
    check(result([' b+ ']).gpa == 3.25, 'Normalisasi B+');
    check(result(['A−']).gpa == 3.75, 'Minus unicode');
    check(result(['C–']).gpa == 1.75, 'En dash');
  },
  'ulang MK memakai periode terbaru bukan terbaik': () {
    final r = result(
      ['A', 'C-'],
      codes: ['MK', 'MK'],
      terms: ['2025/2026 Genap', '2026/2027 Ganjil'],
    );
    check(
      r.gpa == 1.75 && r.usedClassIds.contains('c1') && r.credits == 3,
      'Periode terbaru salah',
    );
  },
  'A+ D+ dan F tetap ditolak tanpa menebak bobot': () {
    for (final v in ['A+', 'D+', 'F']) {
      final r = result([v]);
      check(r.gpa == null && r.issues.isNotEmpty, '$v tidak boleh ditebak');
    }
  },
  'E bernilai nol tetap menambah SKS': () {
    final r = result(['B+', 'E']);
    check(r.gpa == 1.625 && r.credits == 6, 'E harus dihitung');
  },
};
void main() {
  for (final e in gpaPlusCases.entries) {
    e.value();
    print('PASS: ${e.key}');
  }
  print('${gpaPlusCases.length} checks passed');
}
