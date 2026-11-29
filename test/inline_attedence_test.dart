import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mulia_smart_campus/screens/profile_academic_screen.dart';
import 'package:mulia_smart_campus/services/campus_auth_api.dart';
import 'package:mulia_smart_campus/services/local_academic_store.dart';
import 'package:mulia_smart_campus/data/curriculum_data.dart';

class InlinePresenceFixture extends LocalAcademicStore {
  InlinePresenceFixture(super.api, {this.role = 'Dosen'});
  final String role;
  final List<Map<String, dynamic>> records = [];
  int writes = 0;
  @override
  Future<Map<String, dynamic>> view() async => {
    'actor': {'id': 1, 'username': 'dosen1', 'role': role},
    'users': [
      {'id': 1, 'username': 'dosen1', 'role': role},
      {'id': 2, 'username': 'student1', 'role': 'Mahasiswa'},
      {'id': 3, 'username': 'student2', 'role': 'Mahasiswa'}
    ],
    'profiles': {
      '1': {'name': 'Dosen'},
      '2': {'name': 'Mahasiswa Satu', 'nim': '2411015'},
      '3': {'name': 'Tidak Berhak Dilihat', 'nim': '2411016'}
    },
    'classes': [
      for (final id in ['c1', 'c2'])
        {
          'id': id,
          'code': kSemuaMataKuliah.first.kode,
          'teacher': 1,
          'label': id,
          'term': '2026/2027'
        }
    ],
    'rosters': {
      'c1': [2],
      'c2': [2]
    },
    'attendanceRosters': {
      'c1': [2, 2],
      'c2': [2]
    },
    'attendance': records.map((r) => Map<String, dynamic>.from(r)).toList(),
    'krs': [],
    'grades': [],
    'guidance': [],
    'pa': <String, dynamic>{},
  };
  @override
  Future<void> attendance(
      String classId, int student, String date, String status) async {
    if (role != 'Dosen' || student != 2) throw Exception('Akses ditolak');
    writes++;
    records.removeWhere((r) =>
    r['class'] == classId && r['student'] == student && r['date'] == date);
    records.add({
      'class': classId,
      'student': student,
      'date': date,
      'status': status,
      'by': 1
    });
  }
}

void main() {
  Future<void> mount(WidgetTester tester, CampusAuthApi api,
      InlinePresenceFixture store) async {
    tester.view.physicalSize = const Size(360, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        home: ProfileAcademicScreen(
            api: api, store: store, initialSection: 'Absensi')));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'Peserta langsung tampil sekali per kelas, bukan picker atau riwayat duplikat',
          (tester) async {
        final api = CampusAuthApi();
        addTearDown(api.dispose);
        final store = InlinePresenceFixture(api);
        await mount(tester, api, store);
        expect(find.byKey(const ValueKey('presence-c1-2')), findsOneWidget);
        expect(find.byKey(const ValueKey('presence-c2-2')), findsOneWidget);
        expect(find.text('Tidak Berhak Dilihat'), findsNothing);
        expect(find.text('Catat absensi'), findsNothing);
        expect(store.writes, 0);
        expect(tester.takeException(), isNull);
      });
  testWidgets(
      'Empat status tersimpan dan koreksi tidak membuat duplikat tanggal sama',
          (tester) async {
        final api = CampusAuthApi();
        addTearDown(api.dispose);
        final store = InlinePresenceFixture(api);
        await mount(tester, api, store);
        for (final status in ['Hadir', 'Izin', 'Sakit', 'Alpa']) {
          await tester.tap(find.byKey(const ValueKey('presence-status-c1-2')));
          await tester.pumpAndSettle();
          final chip = find.byKey(ValueKey('presence-c1-2-$status'));
          await tester.ensureVisible(chip);
          await tester.tap(chip);
          await tester.pumpAndSettle();
          expect(store.records.length, 1);
          expect(store.records.single['status'], status);
        }
        expect(store.writes, 4);
        expect(store.records.single['class'], 'c1');
        expect(store.records.where((r) => r['class'] == 'c2'), isEmpty);
        expect(find.text('Alpha'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
  testWidgets(
      'Status lama hari ini terbaca; Admin tetap pemantauan tanpa input',
          (tester) async {
        final api = CampusAuthApi();
        addTearDown(api.dispose);
        final store = InlinePresenceFixture(api, role: 'admin');
        store.records.add({
          'class': 'c1',
          'student': 2,
          'date': DateTime.now().toIso8601String().substring(0, 10),
          'status': 'Izin',
          'by': 1
        });
        await mount(tester, api, store);
        expect(find.text('Izin'), findsOneWidget);
        expect(find.byType(PopupMenuButton<String>), findsNothing);
        expect(store.writes, 0);
        expect(tester.takeException(), isNull);
      });
}
