import 'dart:async';
import 'dart:ui' as ui;
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mulia_smart_campus/widgets/account_identity_header.dart';
import 'package:mulia_smart_campus/screens/profile_academic_screen.dart';
import 'package:mulia_smart_campus/services/campus_auth_api.dart';
import 'presensi_room_test.dart' show RoomFixture;

class ProfileFixture extends RoomFixture {
  ProfileFixture(super.api, {super.role, required this.photo});
  final String photo;
  @override
  Future<Map<String, dynamic>> view() async {
    final d = await super.view();
    d['profiles'] = Map<String, dynamic>.from(d['profiles'] as Map);
    (d['profiles'] as Map)['1'] = {
      'name': 'Nama $role',
      'photo': photo,
      'nim': '2411001',
      'semester': 1
    };
    return d;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Read-only repository fixture: never delete a file while the engine may
  // retain its image decoder on Windows. No per-test temporary files needed.
  final photo = File('test/fixtures/profile_identity.png').absolute;
  Future<void> releaseImages(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  }

  test('photo fixture exists and decodes to a real image', () async {
    expect(await photo.exists(), isTrue);
    final codec = await ui.instantiateImageCodec(await photo.readAsBytes());
    try {
      final frame = await codec.getNextFrame();
      try {
        expect(frame.image.width, greaterThan(0));
        expect(frame.image.height, greaterThan(0));
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  });

  for (final role in ['admin', 'Dosen', 'Mahasiswa']) {
    testWidgets('header photo and updated identity after return: $role',
            (tester) async {
          var name = 'Nama $role';
          var opens = 0;
          tester.view.physicalSize = const Size(320, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(MaterialApp(
              home: Scaffold(
                  appBar: AppBar(
                    title: AccountIdentityHeader(
                      user: {'id': 1, 'username': 'akun', 'role': role},
                      loadProfile: () async => {'name': name, 'photo': photo.path},
                      onOpen: () async {
                        opens++;
                        name = 'Nama Baru';
                      },
                    ),
                    actions: [
                      for (var i = 0; i < 3; i++)
                        IconButton(onPressed: () {}, icon: const Icon(Icons.more_vert))
                    ],
                  ))));
          await tester.runAsync(
                  () => Future<void>.delayed(const Duration(milliseconds: 80)));
          await tester.pumpAndSettle();
          expect(find.text('Nama $role'), findsOneWidget);
          expect(
              find.byKey(ValueKey('profile-photo-${photo.path}')), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(find.byTooltip('Buka Profil & akademik'));
          await tester.pump();
          await tester.runAsync(
                  () => Future<void>.delayed(const Duration(milliseconds: 80)));
          await tester.pumpAndSettle();
          expect(opens, 1);
          expect(find.text('Nama Baru'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await releaseImages(tester);
        });
    testWidgets('dashboard role menus and photo: $role', (tester) async {
      final api = CampusAuthApi();
      addTearDown(api.dispose);
      final store = ProfileFixture(api, role: role, photo: photo.path);
      tester.view.physicalSize = const Size(320, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
          MaterialApp(home: ProfileAcademicScreen(api: api, store: store)));
      await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();
      expect(find.text('Nama $role'), findsOneWidget);
      expect(
          find.byKey(ValueKey('profile-photo-${photo.path}')), findsOneWidget);
      for (final menu in [
        'Profil',
        'Jadwal',
        'KRS',
        'Presensi',
        'Nilai',
        'Bimbingan'
      ]) {
        expect(find.byKey(ValueKey('academic-menu-$menu')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('academic-menu-Pengelolaan')),
          role == 'admin' ? findsOneWidget : findsNothing);
      expect(tester.takeException(), isNull);
      // All routes still open the original section, preserving the current fixture/store.
      await tester.tap(find.byKey(const ValueKey('academic-menu-Profil')));
      await tester.pumpAndSettle();
      expect(find.text('Profil'), findsWidgets);
      expect(tester.takeException(), isNull);
      await releaseImages(tester);
    });
  }
  testWidgets('late profile result cannot leak prior account into new header',
          (tester) async {
        final pending = Completer<Map<String, dynamic>>();
        Widget header(int id, Future<Map<String, dynamic>> Function() loader) =>
            MaterialApp(
              home: Scaffold(
                  appBar: AppBar(
                      title: AccountIdentityHeader(
                        user: {'id': id, 'username': 'akun$id', 'role': 'Mahasiswa'},
                        loadProfile: loader,
                        onOpen: () async {},
                      ))),
            );
        await tester.pumpWidget(header(1, () => pending.future));
        await tester.pumpWidget(header(2, () async => {'name': 'Akun Kedua'}));
        await tester.pumpAndSettle();
        pending.complete({'name': 'Nama Akun Lama'});
        await tester.pumpAndSettle();
        expect(find.text('Akun Kedua'), findsOneWidget);
        expect(find.text('Nama Akun Lama'), findsNothing);
        expect(tester.takeException(), isNull);
        await releaseImages(tester);
      });
  testWidgets('missing photo uses readable initials without crashing',
          (tester) async {
        await tester.pumpWidget(MaterialApp(
            home: Scaffold(
                body: CampusProfileAvatar(
                  name: 'Nama Pengguna',
                  photoPath: '${photo.parent.path}/missing-profile-identity.jpg',
                ))));
        await tester
            .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
        await tester.pumpAndSettle();
        expect(find.text('NP'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await releaseImages(tester);
      });
}
