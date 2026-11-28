import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mulia_smart_campus/services/campus_auth_api.dart';
import 'package:mulia_smart_campus/screens/pustaka_screen.dart';

class _ScreenApi extends CampusAuthApi {
  _ScreenApi(this.role);
  final String role;
  @override
  Future<dynamic> request(
      String method,
      String path, [
        Map<String, dynamic>? body,
      ]) async => {
    'id': role == 'admin' ? 1 : 2,
    'username': role == 'admin' ? 'petugas' : 'mahasiswa',
    'role': role,
    'active': 1,
    'approved': 1,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({
      CampusAuthApi.storageKey: jsonEncode({
        'users': [
          {
            'id': 1,
            'username': 'petugas',
            'role': 'admin',
            'active': 1,
            'approved': 1,
          },
          {
            'id': 2,
            'username': 'mahasiswa',
            'role': 'Mahasiswa',
            'active': 1,
            'approved': 1,
          },
        ],
      }),
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('pustaka_notifications'),
          (call) async => call.method == 'enabled' ? false : null,
    );
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('pustaka_notifications'),
      null,
    );
  });
  testWidgets(
    'Mahasiswa melihat UI referensi sendiri dan tidak melihat Pengelolaan',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(home: PustakaScreen(api: _ScreenApi('Mahasiswa'))),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pustaka Kampus'), findsOneWidget);
      expect(find.text('Google Scholar'), findsOneWidget);
      expect(find.text('SINTA Jurnal'), findsOneWidget);
      expect(find.text('Pengelolaan'), findsNothing);
      expect(find.text('Buku / jurnal'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Admin memiliki Pengelolaan dan halaman notifikasi lokal', (
      tester,
      ) async {
    await tester.pumpWidget(
      MaterialApp(home: PustakaScreen(api: _ScreenApi('admin'))),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pengelolaan'), findsOneWidget);
    await tester.tap(find.text('Notifikasi (0)'));
    await tester.pumpAndSettle();
    expect(find.text('Aktifkan / minta izin'), findsOneWidget);
    expect(find.text('Tandai dibaca'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Tanpa sesi API tidak ada role selector atau akses data', (
      tester,
      ) async {
    await tester.pumpWidget(const MaterialApp(home: PustakaScreen()));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Sesi login Pustaka belum terhubung'),
      findsOneWidget,
    );
    expect(find.text('Buku / jurnal'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
