import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mulia_smart_campus/screens/profile_academic_screen.dart';
import 'package:mulia_smart_campus/services/campus_auth_api.dart';
import 'package:mulia_smart_campus/services/local_academic_store.dart';

class GradesFixture extends LocalAcademicStore {
  GradesFixture(super.api, {this.role = 'Mahasiswa'});
  final String role;
  @override
  Future<Map<String, dynamic>> view() async => {
    'actor': {
      'id': role == 'Mahasiswa' ? 2 : 1,
      'username': 'akun',
      'role': role
    },
    'users': [
      {
        'id': 1,
        'username': 'dosen',
        'role': role == 'admin' ? 'admin' : 'Dosen'
      },
      {'id': 2, 'username': 'pandu', 'role': 'Mahasiswa'}
    ],
    'profiles': {
      '2': {'name': 'Pandu', 'nim': '2411019', 'gpa': 4.0, 'semester': 1}
    },
    'classes': [
      {
        'id': 'c1',
        'code': '001000',
        'teacher': 1,
        'label': 'A',
        'term': '2026/2027 Ganjil',
        'room': 'A222',
        'day': 1,
        'start': '08:00',
        'end': '09:40'
      },
      {
        'id': 'c2',
        'code': '110400',
        'teacher': 1,
        'label': 'A',
        'term': '2025/2026 Ganjil',
        'room': 'Lab Jaringan',
        'day': 2,
        'start': '08:00',
        'end': '09:40'
      },
    ],
    'grades': [
      {
        'class': 'c1',
        'student': 2,
        'score': 100.0,
        'letter': 'A',
        'note': 'Good'
      },
      {
        'class': 'c2',
        'student': 2,
        'score': 60.0,
        'letter': 'D',
        'note': 'Catatan nilai lengkap'
      },
    ],
    'attendance': [],
    'rosters': {
      'c1': [2],
      'c2': [2]
    },
    'attendanceRosters': {
      'c1': [2],
      'c2': [2]
    },
    'krs': [],
    'guidance': [],
    'pa': <String, dynamic>{},
  };
}

void main() {
  Future<void> mount(
      WidgetTester tester, CampusAuthApi api, GradesFixture store,
      {String section = 'Nilai'}) async {
    tester.view.physicalSize = const Size(320, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        home: ProfileAcademicScreen(
            api: api, store: store, initialSection: section)));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'one student container, two compact rows and weighted 2.80 not legacy 4.00',
          (tester) async {
        final api = CampusAuthApi();
        addTearDown(api.dispose);
        final store = GradesFixture(api);
        await mount(tester, api, store);
        expect(find.byKey(const ValueKey('grade-student-2')), findsOneWidget);
        expect(find.text('Pandu'), findsOneWidget);
        expect(find.byKey(const ValueKey('grade-row-c1-2')), findsOneWidget);
        expect(find.byKey(const ValueKey('grade-row-c2-2')), findsOneWidget);
        expect(find.text('2.80'), findsOneWidget);
        expect(find.text('4.00'), findsNothing);
        expect(tester.getSize(find.byKey(const ValueKey('grade-row-c1-2'))).height,
            lessThan(90));
        await tester.tap(find.byKey(const ValueKey('grade-row-c2-2')));
        await tester.pumpAndSettle();
        expect(find.text('Catatan: Catatan nilai lengkap'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
  testWidgets('Dosen sees scoped index not a misleading complete GPA',
          (tester) async {
        final api = CampusAuthApi();
        addTearDown(api.dispose);
        final store = GradesFixture(api, role: 'Dosen');
        await mount(tester, api, store);
        expect(find.text('Indeks terlihat'), findsOneWidget);
        expect(find.textContaining('bukan IPK lengkap mahasiswa'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
  testWidgets(
      'student profile uses computed GPA instead of editable legacy GPA',
          (tester) async {
        final api = CampusAuthApi();
        addTearDown(api.dispose);
        final store = GradesFixture(api);
        await mount(tester, api, store, section: 'Profil');
        expect(find.text('IPK otomatis'), findsOneWidget);
        expect(find.text('2.80'), findsOneWidget);
        expect(find.textContaining('IPK • diisi manual'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
}
