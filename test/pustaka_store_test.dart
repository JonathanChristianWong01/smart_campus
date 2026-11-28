import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mulia_smart_campus/services/campus_auth_api.dart';
import 'package:mulia_smart_campus/services/pustaka_store.dart';
import 'package:mulia_smart_campus/services/pustaka_policy.dart';

class _Api extends CampusAuthApi {
  int actor = 1;
  final users = <Map<String, dynamic>>[
    {'id': 1, 'username': 'admin', 'role': 'admin', 'active': 1, 'approved': 1},
    {
      'id': 2,
      'username': 'mahasiswa',
      'role': 'Mahasiswa',
      'active': 1,
      'approved': 1,
    },
    {'id': 3, 'username': 'dosen', 'role': 'Dosen', 'active': 1, 'approved': 1},
  ];
  @override
  Future<dynamic> request(
      String method,
      String path, [
        Map<String, dynamic>? body,
      ]) async {
    if (method != 'GET' || path != '/auth/me') {
      throw Exception('Unexpected mock request.');
    }
    final result = Map<String, dynamic>.from(
      users.firstWhere((u) => u['id'] == actor),
    );
    if (result['active'] != 1 || result['approved'] != 1) {
      throw Exception('Sesi tidak aktif.');
    }
    return result;
  }
}

void main() {
  late _Api api;
  late PustakaStore store;
  late Directory dir;
  late DateTime clock;
  setUp(() async {
    api = _Api();
    clock = DateTime(2026, 3, 1, 10);
    dir = await Directory.systemTemp.createTemp('pustaka_test_');
    SharedPreferences.setMockInitialValues({
      CampusAuthApi.storageKey: jsonEncode({'users': api.users}),
    });
    store = PustakaStore(
      api,
      clock: () => clock,
      documentsDirectory: () async => dir,
    );
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });
  Future<String> item({int copies = 1}) async {
    api.actor = 2;
    await store.addItem(
      title: 'Referensi Algoritma',
      type: 'Buku',
      author: 'Penulis',
      year: '2024',
      url: 'https://example.org/book',
      source: 'Mandiri',
    );
    api.actor = 1;
    final id = ((await store.view())['items'] as List).last['id'] as String;
    await store.reviewItem(id, approve: true, copies: copies);
    return id;
  }

  Future<String> loan(String book, int user) async {
    api.actor = user;
    await store.requestLoan(book);
    return ((await store.view())['loans'] as List).last['id'] as String;
  }

  test('hari kalender inklusif dan URL HTTPS aman', () {
    expect(pustakaLateDays('2026-03-03', DateTime(2026, 3, 3, 23, 59)), 0);
    expect(pustakaLateDays('2026-03-03', DateTime(2026, 3, 4, 0, 1)), 1);
    expect(() => pustakaHttps('javascript:alert(1)'), throwsException);
    expect(
          () => pustakaHttps('https://user:pass@example.com'),
      throwsException,
    );
    expect(pustakaScholar('AI & buku').queryParameters['q'], 'AI & buku');
  });
  test(
    'semua role mengajukan, nonadmin tidak bisa validasi atau mengubah tarif',
        () async {
      for (final user in [1, 2, 3]) {
        api.actor = user;
        await store.addItem(
          title: 'Buku $user',
          type: 'Jurnal',
          author: '',
          year: '',
          url: 'https://example.org/$user',
          source: 'SINTA',
        );
      }
      api.actor = 2;
      final d = await store.view();
      expect((d['items'] as List).length, 1);
      final id = (d['items'] as List).single['id'] as String;
      await expectLater(store.reviewItem(id, approve: true), throwsException);
      await expectLater(
        store.settings(7, 1000, true, 'Kas petugas'),
        throwsException,
      );
    },
  );
  test(
    'duplikasi pinjam dicegah dan stok diverifikasi atomik saat persetujuan',
        () async {
      final book = await item();
      final l1 = await loan(book, 2);
      await expectLater(store.requestLoan(book), throwsException);
      final l2 = await loan(book, 3);
      api.actor = 1;
      await expectLater(
        Future.wait([
          store.approveLoan(l1, DateTime(2026, 3, 3)),
          store.approveLoan(l2, DateTime(2026, 3, 3)),
        ]),
        throwsException,
      );
      final loans = (await store.view())['loans'] as List;
      expect(loans.where((l) => l['status'] == 'borrowed').length, 1);
    },
  );
  test(
    'pinjaman privat dan pengguna tidak dapat bertindak sebagai Admin',
        () async {
      final book = await item(copies: 2);
      final id = await loan(book, 2);
      api.actor = 3;
      expect((await store.view())['loans'], isEmpty);
      await expectLater(
        store.approveLoan(id, DateTime(2026, 3, 3)),
        throwsException,
      );
      await expectLater(store.requestReturn(id), throwsException);
    },
  );
  test(
    'tarif snapshot, permintaan kembali tidak membekukan, tanggal aktual membekukan denda',
        () async {
      final book = await item();
      api.actor = 1;
      await store.settings(7, 1000, true, 'Petugas resmi');
      final id = await loan(book, 2);
      api.actor = 1;
      await store.approveLoan(id, DateTime(2026, 3, 3));
      await store.settings(7, 5000, true, 'Petugas resmi');
      clock = DateTime(2026, 3, 5);
      api.actor = 2;
      await store.requestReturn(id);
      clock = DateTime(2026, 3, 6);
      expect(((await store.view())['loans'] as List).single['fine'], 3000);
      api.actor = 1;
      await store.confirmReturn(
        id,
        DateTime(2026, 3, 5),
        'Diterima tanggal 5; pencatatan tanggal 6',
      );
      clock = DateTime(2026, 4, 1);
      final result = ((await store.view())['loans'] as List).single;
      expect(result['fine'], 2000);
      expect(result['rate'], 1000);
    },
  );
  test(
    'bukti privat, tidak otomatis lunas, Admin verifikasi dan cegah verifikasi ulang',
        () async {
      final book = await item();
      api.actor = 1;
      await store.settings(7, 1000, true, 'Kas resmi');
      final id = await loan(book, 2);
      api.actor = 1;
      await store.approveLoan(id, DateTime(2026, 3, 3));
      clock = DateTime(2026, 3, 5);
      await store.confirmReturn(id, clock, '');
      final file = File('${dir.path}/bukti.jpg');
      await file.writeAsBytes([255, 216, 255, 224, 1, 2, 3, 4]);
      api.actor = 2;
      await store.uploadProof(id, file.path);
      var data = await store.view();
      final payment = (data['payments'] as List).single['id'] as String;
      expect((data['loans'] as List).single['paid'], false);
      api.actor = 3;
      await expectLater(store.proofPath(payment), throwsException);
      await expectLater(
        store.verifyPayment(payment, true, ''),
        throwsException,
      );
      api.actor = 1;
      await store.verifyPayment(payment, true, '');
      await expectLater(
        store.verifyPayment(payment, true, ''),
        throwsException,
      );
      api.actor = 2;
      data = await store.view();
      expect((data['loans'] as List).single['paid'], true);
      await expectLater(store.uploadProof(id, file.path), throwsException);
    },
  );
  test(
    'notifikasi akun terpisah dan pengingat pinjaman berhenti setelah kembali',
        () async {
      final book = await item();
      final id = await loan(book, 2);
      api.actor = 1;
      await store.approveLoan(id, DateTime(2026, 3, 3));
      expect(
        (await store.reminders()).where(
              (p) => p['at'] == DateTime(2026, 3, 3, 9).millisecondsSinceEpoch,
        ),
        isNotEmpty,
      );
      api.actor = 3;
      expect((await store.view())['notices'], isEmpty);
      api.actor = 2;
      await store.markRead();
      expect(
        ((await store.view())['notices'] as List).every(
              (n) => n['read'] == true,
        ),
        true,
      );
      api.actor = 1;
      clock = DateTime(2026, 3, 2);
      await store.confirmReturn(id, clock, '');
      expect(
        (await store.reminders()).where(
              (p) => p['at'] == DateTime(2026, 3, 3, 9).millisecondsSinceEpoch,
        ),
        isEmpty,
      );
    },
  );
}
