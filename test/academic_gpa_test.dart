import 'package:flutter_test/flutter_test.dart';
import 'package:mulia_smart_campus/utils/academic_gpa.dart';

void main() {
  final classes = <Map<String, dynamic>>[
    {'id': 'a', 'code': 'MK1', 'term': '2025/2026 Ganjil'},
    {'id': 'b', 'code': 'MK2', 'term': '2025/2026 Ganjil'},
    {'id': 'c', 'code': 'MK1', 'term': '2026/2027 Ganjil'},
    {'id': 'd', 'code': 'MK1', 'term': '2026/2027 Genap'},
  ];
  Map<String, dynamic> grade(String c, String letter,
      {int student = 1, String? updated, double score = 80}) =>
      {
        'class': c,
        'student': student,
        'letter': letter,
        'score': score,
        if (updated != null) 'updated': updated
      };
  AcademicGpaResult calc(List<Map<String, dynamic>> grades,
      {List<Map<String, dynamic>>? cls}) =>
      calculateAcademicGpa(
          student: 1,
          grades: grades,
          classes: cls ?? classes,
          creditsByCourse: {'MK1': 3, 'MK2': 2});
  test('weighted result, not arithmetic average', () {
    final r = calc([grade('a', 'A'), grade('b', 'D')]);
    expect(r.gpa, closeTo(2.8, 1e-10));
    expect(r.credits, 5);
    expect(r.qualityPoints, 14);
  });
  test('no grades is no GPA; E is zero and contributes credits', () {
    expect(calc([]).gpa, isNull);
    final r = calc([grade('a', 'E', score: 0)]);
    expect(r.gpa, 0);
    expect(r.credits, 3);
  });
  test('latest period rather than best grade and input order', () {
    final r = calc([grade('c', 'C'), grade('b', 'D'), grade('a', 'A')]);
    expect(r.gpa, closeTo(1.6, 1e-10));
    expect(r.usedClassIds, {'c', 'b'});
    expect(r.replacedCount, 1);
    expect(calc([grade('d', 'D'), grade('c', 'A')]).gpa, 1);
  });
  test('student isolation and missing classes', () {
    final r = calc(
        [grade('a', 'A', student: 2), grade('b', 'B'), grade('missing', 'A')]);
    expect(r.gpa, 3);
    expect(r.credits, 2);
    expect(r.issues.length, 1);
  });
  test('invalid latest final grade not replaced by earlier higher grade', () {
    final r = calc([grade('a', 'A'), grade('c', 'A-'), grade('b', 'C')]);
    expect(r.gpa, 2);
    expect(r.usedClassIds, {'b'});
    expect(r.issues.length, 1);
  });
  test('unknown repeated term and ambiguous same-period grade are excluded',
          () {
        expect(
            calc([
              grade('a', 'A'),
              grade('c', 'B')
            ], cls: [
              {'id': 'a', 'code': 'MK1', 'term': 'tidak jelas'},
              classes[2],
            ]).gpa,
            isNull);
        expect(
            calc([
              grade('a', 'A'),
              grade('c', 'B')
            ], cls: [
              classes[0],
              {'id': 'c', 'code': 'MK1', 'term': '2025/2026 Ganjil'},
            ]).gpa,
            isNull);
      });
  test('same-period uniquely latest correction and strict SKS/score validation',
          () {
        final r = calc([
          grade('a', 'A', updated: '2026-01-01T00:00:00Z'),
          grade('c', 'D', updated: '2026-01-02T00:00:00Z')
        ], cls: [
          classes[0],
          {'id': 'c', 'code': 'MK1', 'term': '2025/2026 Ganjil'},
        ]);
        expect(r.gpa, 1);
        expect(calc([grade('a', 'A', score: double.nan)]).gpa, isNull);
        expect(
            calculateAcademicGpa(
                student: 1,
                grades: [grade('a', 'A')],
                classes: classes,
                creditsByCourse: {}).gpa,
            isNull);
      });
  test('term parser accepts spacing/case but does not guess semesters', () {
    expect(academicTermRank('2025 / 2026 gAnJiL'), 4050);
    expect(academicTermRank('2025/2026 Genap'), 4051);
    expect(academicTermRank('2026/2025 Ganjil'), isNull);
    expect(academicTermRank('2025/2026'), isNull);
  });
}
