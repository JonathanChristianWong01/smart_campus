import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mulia_smart_campus/screens/profile_academic_screen.dart';
import 'package:mulia_smart_campus/services/campus_auth_api.dart';
import 'package:mulia_smart_campus/services/local_academic_store.dart';
import 'package:mulia_smart_campus/utils/presensi_room_groups.dart';
import 'package:mulia_smart_campus/data/curriculum_data.dart';

class RoomFixture extends LocalAcademicStore {
  RoomFixture(super.api, {this.role = 'Dosen'});
  final String role;
  final records = <Map<String, dynamic>>[];
  int writes = 0;
  @override
  Future<Map<String, dynamic>> view() async => {
    'actor': {'id': 1, 'username': 'dosen1', 'role': role},
    'users': [
      {'id': 1, 'username': 'dosen1', 'role': role},
      {'id': 2, 'username': 'pandu', 'role': 'Mahasiswa'},
      {'id': 3, 'username': 'farel', 'role': 'Mahasiswa'},
      {'id': 4, 'username': 'hidden', 'role': 'Mahasiswa'},
    ],
    'profiles': {
      '2': {'name': 'Pandu', 'nim': '2411019'},
      '3': {'name': 'Muhammad Farel Moeloek', 'nim': '2411035'},
      '4': {'name': 'Tidak Berhak Dilihat'}
    },
    'classes': [
      for (final id in ['c1', 'c2', 'c3'])
        {
          'id': id,
          'code': kSemuaMataKuliah.first.kode,
          'teacher': 1,
          'label': 'A',
          'term': '2026/2027',
          'room': id == 'c3'
              ? 'Lab Jaringan'
              : id == 'c2'
              ? ' a222 '
              : 'A222',
          'day': 1,
          'start': id == 'c2' ? '10:00' : '08:00',
          'end': '12:00'
        },
    ],
    'rosters': {
      'c1': [2, 3],
      'c2': [2],
      'c3': [3]
    },
    'attendanceRosters': {
      'c1': [2, 2, 3],
      'c2': [2],
      'c3': [3]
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
    if (role != 'Dosen') throw Exception('Akses ditolak');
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
  test('room grouping normalizes whitespace and case without merging classes',
          () {
        final source = [
          {'id': 'x', 'room': ' Lab   Jaringan ', 'day': 2, 'start': '10:00'},
          {'id': 'y', 'room': 'lab jaringan', 'day': 1, 'start': '08:00'},
          {'id': 'z', 'room': 'A222', 'day': 1, 'start': '08:00'},
          {'id': 'n', 'room': '', 'day': 1, 'start': '08:00'},
        ];
        final grouped = groupPresensiByRoom(source);
        expect(grouped.length, 3);
        expect(grouped.first.label, 'Ruang A222');
        expect(grouped[1].classes.map((c) => c['id']), ['y', 'x']);
        expect(grouped.last.label, 'Ruang belum diisi');
        expect(source.first['id'], 'x');
      });
  Future<void> mount(WidgetTester tester, RoomFixture store,
      {double width = 360}) async {
    tester.view.physicalSize = Size(width, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        home: ProfileAcademicScreen(
            api: store.api, store: store, initialSection: 'Absensi')));
    await tester.pumpAndSettle();
  }

  testWidgets('room headers, compact rows, alias and no unauthorized student',
          (tester) async {
        final api = CampusAuthApi();
        addTearDown(api.dispose);
        final store = RoomFixture(api);
        await mount(tester, store);
        expect(find.byKey(const ValueKey('presence-room-a222')), findsOneWidget);
        expect(find.byKey(const ValueKey('presence-room-lab jaringan')),
            findsOneWidget);
        expect(find.byKey(const ValueKey('presence-c1-2')), findsOneWidget);
        expect(find.byKey(const ValueKey('presence-c2-2')), findsOneWidget);
        expect(find.text('Tidak Berhak Dilihat'), findsNothing);
        expect(find.text('Absensi'), findsNothing);
        expect(find.text('Presensi'), findsWidgets);
        expect(tester.getSize(find.byKey(const ValueKey('presence-c1-2'))).height,
            lessThan(100));
        expect(store.writes, 0);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
  testWidgets(
      'all statuses persist per class, correction no duplicate and Alpha stores Alpa',
          (tester) async {
        final api = CampusAuthApi();
        addTearDown(api.dispose);
        final store = RoomFixture(api);
        await mount(tester, store);
        for (final value in ['Hadir', 'Izin', 'Sakit', 'Alpa']) {
          await tester.tap(find.byKey(const ValueKey('presence-status-c1-2')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(ValueKey('presence-c1-2-$value')));
          await tester.pumpAndSettle();
          expect(store.records.length, 1);
          expect(store.records.single['status'], value);
          expect(store.records.single['class'], 'c1');
          expect(store.records.single['student'], 2);
        }
        expect(store.records.where((r) => r['class'] == 'c2'), isEmpty);
        expect(store.records.where((r) => r['student'] == 3), isEmpty);
        expect(store.writes, 4);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
  testWidgets('Admin is read-only and existing attendance retained',
          (tester) async {
        final api = CampusAuthApi();
        addTearDown(api.dispose);
        final store = RoomFixture(api, role: 'admin');
        store.records.add({
          'class': 'c1',
          'student': 2,
          'date': DateTime.now().toIso8601String().substring(0, 10),
          'status': 'Izin',
          'by': 1
        });
        await mount(tester, store, width: 320);
        expect(find.byType(PopupMenuButton<String>), findsNothing);
        expect(find.text('Izin'), findsOneWidget);
        expect(store.writes, 0);
        expect(store.records.length, 1);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
}
