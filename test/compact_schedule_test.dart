import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mulia_smart_campus/screens/profile_academic_screen.dart';
import 'package:mulia_smart_campus/services/campus_auth_api.dart';
import 'compact_grades_test.dart' show GradesFixture;

class ScheduleFixture extends GradesFixture {
  ScheduleFixture(super.api, {super.role});
  @override
  Future<Map<String, dynamic>> view() async {
    final d = await super.view();
    d['users'] = [
      ...(d['users'] as List),
      {'id': 3, 'username': 'pengampu', 'role': 'Dosen'}
    ];
    for (final c in d['classes'] as List) {
      c['teacher'] = 3;
    }
    return d;
  }
}

void main() {
  for (final role in ['Mahasiswa', 'Dosen', 'admin']) {
    testWidgets('compact schedule and complete details for $role',
            (tester) async {
          final api = CampusAuthApi();
          addTearDown(api.dispose);
          final store = ScheduleFixture(api, role: role);
          tester.view.physicalSize = const Size(320, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(MaterialApp(
              home: ProfileAcademicScreen(
                  api: api, store: store, initialSection: 'Jadwal')));
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('schedule-row-c1')), findsOneWidget);
          expect(find.byKey(const ValueKey('schedule-row-c2')), findsOneWidget);
          expect(
              tester.getSize(find.byKey(const ValueKey('schedule-row-c1'))).height,
              lessThanOrEqualTo(64));
          expect(find.byKey(const ValueKey('schedule-edit-c1')),
              role == 'admin' ? findsOneWidget : findsNothing);
          await tester.tap(find.byKey(const ValueKey('schedule-row-c1')));
          await tester.pumpAndSettle();
          expect(find.text('Waktu: 08:00–09:40'), findsOneWidget);
          expect(find.text('Ruang: A222'), findsOneWidget);
          expect(find.text('Periode: 2026/2027 Ganjil'), findsOneWidget);
          expect(find.text('Pengampu: pengampu (pengampu)'), findsOneWidget);
          expect(find.byKey(const ValueKey('schedule-detail-edit-c1')),
              role == 'admin' ? findsOneWidget : findsNothing);
          await tester.tap(find.text('Tutup'));
          await tester.pumpAndSettle();
          if (role == 'admin') {
            await tester.tap(find.byKey(const ValueKey('schedule-edit-c1')));
            await tester.pumpAndSettle();
            expect(find.text('Edit kelas / jadwal'), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        });
  }
}
