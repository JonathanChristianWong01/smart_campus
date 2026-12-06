import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'campus_auth_api.dart';
import 'pustaka_policy.dart';

/// Satu HP, bukan otorisasi perpustakaan/server/payment gateway produksi.
class PustakaStore {
  PustakaStore(this.api, {DateTime Function()? clock, this.documentsDirectory})
      : now = clock ?? DateTime.now;
  final CampusAuthApi api;
  final DateTime Function() now;
  final Future<Directory> Function()? documentsDirectory;
  static const key = 'smart_campus_pustaka_v1';
  static Future<void>? _tail;
  Future<T> _serial<T>(Future<T> Function() op) {
    final previous = _tail;
    final future = previous == null
        ? Future<T>.sync(op)
        : previous.then((_) => op());
    final settled = future.then<void>(
          (_) {},
      onError: (Object _, StackTrace __) {},
    );
    _tail = settled;
    settled.then<void>((_) {
      if (identical(_tail, settled)) {
        _tail = null;
      }
    });
    return future;
  }

  Future<Map<String, dynamic>> _actor() async =>
      Map<String, dynamic>.from(await api.request('GET', '/auth/me') as Map);
  bool _admin(Map a) => a['role'] == 'admin';
  void _requireAdmin(Map a) {
    if (!_admin(a)) {
      throw Exception('Hanya Admin yang dapat melakukan tindakan ini.');
    }
  }

  List<Map<String, dynamic>> _rows(Map d, String key) =>
      (d[key] as List).cast<Map<String, dynamic>>();
  Map<String, dynamic> _find(Map d, String table, String id) =>
      _rows(d, table).firstWhere(
            (r) => r['id'] == id,
        orElse: () => throw Exception('Catatan tidak ditemukan.'),
      );
  Future<Map<String, dynamic>> _read() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(key);
    if (raw == null) {
      return {
        'version': 1,
        'next': 1,
        'nextNotice': 1,
        'settings': {
          'days': 7,
          'rate': 0,
          'fineEnabled': false,
          'paymentInfo': 'Hubungi petugas Pustaka untuk cara pembayaran.',
        },
        'items': <Map<String, dynamic>>[],
        'loans': <Map<String, dynamic>>[],
        'payments': <Map<String, dynamic>>[],
        'notices': <Map<String, dynamic>>[],
        'audit': <Map<String, dynamic>>[],
      };
    }
    try {
      final d = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      if (d['version'] != 1 ||
          d['next'] is! int ||
          d['nextNotice'] is! int ||
          d['settings'] is! Map ||
          [
            'items',
            'loans',
            'payments',
            'notices',
            'audit',
          ].any((k) => d[k] is! List)) {
        throw const FormatException();
      }
      for (final table in ['items', 'loans', 'payments', 'notices', 'audit']) {
        d[table] = (d[table] as List)
            .map((r) => Map<String, dynamic>.from(r as Map))
            .toList();
      }
      return d;
    } catch (_) {
      throw Exception(
        'Data Pustaka tidak dapat dibaca. Jangan hapus data aplikasi; pulihkan cadangan.',
      );
    }
  }

  String _id(Map d, String prefix) {
    final n = d['next'] as int;
    d['next'] = n + 1;
    return '$prefix$n';
  }

  int _nid(Map d) {
    final n = d['nextNotice'] as int;
    if (n >= 2000000000) {
      throw Exception('Batas ID pengingat tercapai. Hubungi pengelola.');
    }
    d['nextNotice'] = n + 1;
    return n;
  }

  String _text(String value, int max, {bool required = false}) {
    final text = value.trim();
    if ((required && text.isEmpty) || text.length > max) {
      throw Exception('Isian wajib kosong atau melebihi $max karakter.');
    }
    return text;
  }

  void _audit(Map d, Map a, String action, String ref) {
    _rows(d, 'audit').add({
      'id': _id(d, 'a'),
      'actor': a['id'],
      'action': action,
      'ref': ref,
      'at': now().toIso8601String(),
    });
  }

  void _notice(
      Map d,
      int recipient,
      String body, {
        String? loan,
        String? unique,
      }) {
    if (unique != null &&
        _rows(d, 'notices').any((r) => r['unique'] == unique)) {
      return;
    }
    _rows(d, 'notices').add({
      'id': _id(d, 'n'),
      'recipient': recipient,
      'body': body,
      'loan': loan,
      'unique': unique,
      'read': false,
      'at': now().toIso8601String(),
      'osId': _nid(d),
      'osAt': now().add(const Duration(seconds: 5)).millisecondsSinceEpoch,
    });
  }

  Future<List<int>> _admins() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(CampusAuthApi.storageKey);
    if (raw == null) {
      throw Exception('Akun lokal tidak ditemukan.');
    }
    return (((jsonDecode(raw) as Map)['users'] as List).where(
          (u) => u['role'] == 'admin' && u['active'] == 1 && u['approved'] == 1,
    )).map((u) => u['id'] as int).toList();
  }

  Future<void> _notifyAdmins(Map d, String body, {String? loan}) async {
    for (final id in await _admins()) {
      _notice(d, id, body, loan: loan);
    }
  }

  Future<void> _save(Map<String, dynamic> d, Map a) async {
    final fresh = await _actor();
    if (fresh['id'] != a['id'] || fresh['role'] != a['role']) {
      throw Exception('Sesi berubah. Muat ulang layar.');
    }
    final p = await SharedPreferences.getInstance();
    const backupKey = 'smart_campus_pustaka_backup_before_redesign_v1';
    final original = p.getString(key);
    if (original != null && p.getString(backupKey) == null) {
      if (!await p.setString(backupKey, original))
        throw Exception('Backup lokal gagal. Tidak ada perubahan.');
    }
    if (!await p.setString(key, jsonEncode(d))) {
      throw Exception('Gagal menyimpan Pustaka. Periksa penyimpanan.');
    }
  }

  Future<void> _write(
      Future<void> Function(Map<String, dynamic> d, Map<String, dynamic> a) op,
      ) => _serial(() async {
    final a = await _actor();
    final d = await _read();
    await op(d, a);
    await _save(d, a);
  });
  int fine(Map loan, {DateTime? at}) {
    if (loan['due'] == null || loan['fineEnabled'] != true) {
      return 0;
    }
    final cutoff = loan['returnedAt'] == null
        ? (at ?? now())
        : DateTime.parse(loan['returnedAt'] as String);
    return pustakaLateDays(loan['due'] as String, cutoff) *
        (loan['rate'] as int);
  }

  Future<Map<String, dynamic>> view() => _serial(() async {
    final a = await _actor();
    final d = await _read();
    bool changed = false;
    for (final loan in _rows(
      d,
      'loans',
    ).where((l) => ['borrowed', 'return_requested'].contains(l['status']))) {
      if (loan['beforeNid'] is! int) {
        loan['beforeNid'] = _nid(d);
        changed = true;
      }
      final due = DateTime.parse(loan['due'] as String);
      final today = DateTime(now().year, now().month, now().day);
      if (!today.isBefore(due.subtract(const Duration(days: 1)))) {
        final unique = '${loan['id']}_due';
        if (!_rows(d, 'notices').any((n) => n['unique'] == unique)) {
          _notice(
            d,
            loan['borrower'] as int,
            'Peminjaman ${loan['title']} jatuh tempo ${loan['due']}.',
            loan: loan['id'] as String,
            unique: unique,
          );
          changed = true;
        }
      }
      if (pustakaLateDays(loan['due'] as String, now()) > 0) {
        final unique = '${loan['id']}_late';
        if (!_rows(d, 'notices').any((n) => n['unique'] == unique)) {
          _notice(
            d,
            loan['borrower'] as int,
            'Peminjaman ${loan['title']} terlambat. Denda sementara ${pustakaRupiah(fine(loan))}.',
            loan: loan['id'] as String,
            unique: unique,
          );
          changed = true;
        }
      }
    }
    if (changed) {
      await _save(d, a);
    }
    final loans = _rows(d, 'loans')
        .where((l) => _admin(a) || l['borrower'] == a['id'])
        .map((l) => {...l, 'fine': fine(l)})
        .toList();
    final ids = loans.map((l) => l['id']).toSet();
    final items = _rows(d, 'items')
        .where(
          (i) =>
      _admin(a) || i['status'] == 'approved' || i['owner'] == a['id'],
    )
        .map(
          (i) => {
        'isbn': '',
        'category': 'Umum',
        'publisher': '',
        'shelf': '',
        'description': '',
        'cover': null,
        ...i,
        'loanCount': _rows(d, 'loans')
            .where(
              (l) =>
          l['item'] == i['id'] &&
              [
                'borrowed',
                'return_requested',
                'returned',
              ].contains(l['status']),
        )
            .length,
        'available':
        (i['copies'] as int) -
            _rows(d, 'loans')
                .where(
                  (l) =>
              l['item'] == i['id'] &&
                  [
                    'approved',
                    'ready',
                    'borrowed',
                    'return_requested',
                  ].contains(l['status']),
            )
                .length,
      },
    )
        .toList();
    return {
      'actor': a,
      'settings': d['settings'],
      'items': items,
      'loans': loans,
      'payments': _rows(
        d,
        'payments',
      ).where((p) => ids.contains(p['loan'])).toList(),
      'notices': _rows(
        d,
        'notices',
      ).where((n) => n['recipient'] == a['id']).toList(),
      'audit': _admin(a) ? _rows(d, 'audit').reversed.take(200).toList() : [],
    };
  });
  Future<void> addItem({
    required String title,
    required String type,
    required String author,
    required String year,
    required String url,
    required String source,
  }) => _write((d, a) async {
    if (!['Buku', 'Jurnal'].contains(type) ||
        !['Mandiri', 'Google Scholar', 'SINTA'].contains(source)) {
      throw Exception('Jenis atau sumber tidak valid.');
    }
    final link = url.trim().isEmpty ? '' : pustakaHttps(url).toString();
    if (source != 'Mandiri' && link.isEmpty) {
      throw Exception('Sertakan tautan referensi yang Anda pilih.');
    }
    if (year.trim().isNotEmpty &&
        (int.tryParse(year) == null ||
            int.parse(year) < 1500 ||
            int.parse(year) > now().year + 1)) {
      throw Exception('Tahun terbit tidak valid.');
    }
    final id = _id(d, 'b');
    _rows(d, 'items').add({
      'id': id,
      'title': _text(title, 200, required: true),
      'type': type,
      'author': _text(author, 200),
      'year': year.trim(),
      'url': link,
      'source': source,
      'owner': a['id'],
      'ownerName': a['username'],
      'copies': 0,
      'status': 'pending',
      'reason': '',
      'created': now().toIso8601String(),
    });
    _audit(d, a, 'Ajukan koleksi', id);
    await _notifyAdmins(d, 'Pengajuan koleksi baru: ${title.trim()}.');
  });
  Future<void> reviewItem(
      String id, {
        required bool approve,
        int copies = 1,
        String reason = '',
      }) => _write((d, a) async {
    _requireAdmin(a);
    final item = _find(d, 'items', id);
    if (!['pending', 'approved'].contains(item['status'])) {
      throw Exception('Koleksi tidak dapat diubah pada status ini.');
    }
    if (approve && (copies < 1 || copies > 999)) {
      throw Exception('Jumlah unit harus 1–999.');
    }
    final active = _rows(d, 'loans')
        .where(
          (l) =>
      l['item'] == id &&
          [
            'approved',
            'ready',
            'borrowed',
            'return_requested',
          ].contains(l['status']),
    )
        .length;
    if (approve && copies < active) {
      throw Exception(
        'Jumlah unit tidak boleh di bawah unit yang masih dipinjam.',
      );
    }
    if (!approve && item['status'] != 'pending') {
      throw Exception('Gunakan arsip untuk koleksi yang sudah disetujui.');
    }
    item['status'] = approve ? 'approved' : 'rejected';
    item['copies'] = approve ? copies : 0;
    item['reason'] = _text(reason, 500, required: !approve);
    _audit(d, a, approve ? 'Validasi koleksi' : 'Tolak koleksi', id);
    _notice(
      d,
      item['owner'] as int,
      'Koleksi ${item['title']}: ${pustakaStatus(item['status'] as String)}. ${item['reason']}',
    );
  });
  Future<void> archiveItem(String id) => _write((d, a) async {
    _requireAdmin(a);
    final item = _find(d, 'items', id);
    if (_rows(d, 'loans').any(
          (l) =>
      l['item'] == id &&
          [
            'requested',
            'approved',
            'ready',
            'borrowed',
            'return_requested',
          ].contains(l['status']),
    )) {
      throw Exception(
        'Selesaikan pengajuan dan pengembalian sebelum mengarsipkan.',
      );
    }
    item['status'] = 'archived';
    _audit(d, a, 'Arsip koleksi', id);
  });
  Future<void> requestLoan(String itemId) => _write((d, a) async {
    final item = _find(d, 'items', itemId);
    if (item['status'] != 'approved') {
      throw Exception('Koleksi belum divalidasi Admin.');
    }
    if (_rows(d, 'loans').any(
          (l) =>
      l['item'] == itemId &&
          l['borrower'] == a['id'] &&
          [
            'requested',
            'approved',
            'ready',
            'borrowed',
            'return_requested',
          ].contains(l['status']),
    )) {
      throw Exception(
        'Anda sudah memiliki pengajuan/pinjaman aktif untuk koleksi ini.',
      );
    }
    if (_rows(d, 'loans')
        .where(
          (l) =>
      l['item'] == itemId &&
          [
            'approved',
            'ready',
            'borrowed',
            'return_requested',
          ].contains(l['status']),
    )
        .length >=
        item['copies']) {
      throw Exception('Belum ada unit tersedia.');
    }
    final id = _id(d, 'l');
    _rows(d, 'loans').add({
      'id': id,
      'item': itemId,
      'title': item['title'],
      'borrower': a['id'],
      'borrowerName': a['username'],
      'status': 'requested',
      'created': now().toIso8601String(),
      'reason': '',
      'due': null,
      'returnedAt': null,
      'rate': 0,
      'fineEnabled': false,
      'paid': false,
    });
    _audit(d, a, 'Ajukan pinjam', id);
    _notice(
      d,
      a['id'] as int,
      'Pengajuan ${item['title']} menunggu Admin.',
      loan: id,
    );
    await _notifyAdmins(
      d,
      'Pengajuan pinjam ${item['title']} oleh ${a['username']}.',
      loan: id,
    );
  });
  Future<void> approveLoan(String id, DateTime due) => _write((d, a) async {
    _requireAdmin(a);
    final loan = _find(d, 'loans', id);
    final item = _find(d, 'items', loan['item'] as String);
    if (loan['status'] != 'requested' || item['status'] != 'approved') {
      throw Exception('Pengajuan tidak bisa disetujui.');
    }
    final date = DateTime(due.year, due.month, due.day);
    final today = DateTime(now().year, now().month, now().day);
    if (date.isBefore(today) ||
        date.isAfter(today.add(const Duration(days: 60)))) {
      throw Exception('Jatuh tempo harus hari ini hingga 60 hari ke depan.');
    }
    final p = await SharedPreferences.getInstance();
    final users =
    (jsonDecode(p.getString(CampusAuthApi.storageKey)!) as Map)['users']
    as List;
    if (!users.any(
          (u) =>
      u['id'] == loan['borrower'] && u['active'] == 1 && u['approved'] == 1,
    )) {
      throw Exception('Akun peminjam sudah tidak aktif/dihapus.');
    }
    final used = _rows(d, 'loans')
        .where(
          (l) =>
      l['item'] == item['id'] &&
          [
            'approved',
            'ready',
            'borrowed',
            'return_requested',
          ].contains(l['status']),
    )
        .length;
    if (used >= item['copies']) {
      throw Exception('Unit habis; pengajuan lain telah disetujui.');
    }
    loan['status'] = 'approved';
    loan['loanDays'] = date.difference(today).inDays.clamp(1, 60);
    loan['approvedAt'] = now().toIso8601String();
    loan['pickupCode'] = _pickupCode(d);
    loan['due'] = null;
    loan['fineEnabled'] = d['settings']['fineEnabled'];
    loan['rate'] = d['settings']['rate'];
    loan['dueNid'] = _nid(d);
    loan['lateNid'] = _nid(d);
    _audit(d, a, 'Setujui pinjam', id);
    _notice(
      d,
      loan['borrower'] as int,
      '${loan['title']} disetujui. Tunggu siap diambil. Kode ${loan['pickupCode']}. Durasi ${loan['loanDays']} hari sejak diambil. Tarif terlambat ${pustakaRupiah(loan['fineEnabled'] == true ? loan['rate'] as int : 0)}/hari.',
      loan: id,
    );
  });
  Future<void> rejectLoan(String id, String reason) => _write((d, a) async {
    _requireAdmin(a);
    final loan = _find(d, 'loans', id);
    if (loan['status'] != 'requested') {
      throw Exception('Status sudah berubah.');
    }
    loan['status'] = 'rejected';
    loan['reason'] = _text(reason, 500, required: true);
    _audit(d, a, 'Tolak pinjam', id);
    _notice(
      d,
      loan['borrower'] as int,
      'Pengajuan ${loan['title']} ditolak. ${loan['reason']}',
      loan: id,
    );
  });
  Future<void> cancelLoan(String id) => _write((d, a) async {
    final loan = _find(d, 'loans', id);
    if (loan['borrower'] != a['id'] ||
        !['requested', 'approved', 'ready'].contains(loan['status'])) {
      throw Exception(
        'Hanya pemohon dapat membatalkan sebelum buku diserahkan.',
      );
    }
    loan['status'] = 'cancelled';
    _audit(d, a, 'Batalkan pinjam', id);
  });
  Future<void> requestReturn(String id) => _write((d, a) async {
    final loan = _find(d, 'loans', id);
    if (loan['borrower'] != a['id'] || loan['status'] != 'borrowed') {
      throw Exception('Hanya peminjam dapat mengajukan pengembalian aktif.');
    }
    loan['status'] = 'return_requested';
    loan['returnRequestedAt'] = now().toIso8601String();
    _audit(d, a, 'Ajukan kembali', id);
    await _notifyAdmins(
      d,
      'Konfirmasi pengembalian ${loan['title']} oleh ${loan['borrowerName']}.',
      loan: id,
    );
  });
  Future<void> confirmReturn(
      String id,
      DateTime actualDate,
      String note,
      ) => _write((d, a) async {
    _requireAdmin(a);
    final loan = _find(d, 'loans', id);
    if (!['borrowed', 'return_requested'].contains(loan['status'])) {
      throw Exception('Pinjaman tidak aktif.');
    }
    final date = DateTime(actualDate.year, actualDate.month, actualDate.day);
    final borrowed = DateTime.parse(loan['borrowedAt'] as String);
    final first = DateTime(borrowed.year, borrowed.month, borrowed.day);
    final today = DateTime(now().year, now().month, now().day);
    if (date.isBefore(first) || date.isAfter(today)) {
      throw Exception('Tanggal pengembalian aktual tidak valid.');
    }
    loan['returnNote'] = _text(note, 500, required: date.isBefore(today));
    loan['returnedAt'] = pustakaDate(date);
    loan['status'] = 'returned';
    loan['confirmedAt'] = now().toIso8601String();
    loan['finalFine'] = fine(loan);
    loan['paid'] = fine(loan) == 0;
    _audit(d, a, 'Konfirmasi kembali', id);
    _notice(
      d,
      loan['borrower'] as int,
      '${loan['title']} dikembalikan. Denda final ${pustakaRupiah(fine(loan))}.',
      loan: id,
    );
  });
  Future<void> settings(int days, int rate, bool enabled, String info) =>
      _write((d, a) async {
        _requireAdmin(a);
        if (days < 1 ||
            days > 60 ||
            rate < 0 ||
            rate > 1000000 ||
            (enabled && rate == 0)) {
          throw Exception('Durasi 1–60 hari; tarif aktif Rp1–1.000.000/hari.');
        }
        d['settings'] = {
          'days': days,
          'rate': rate,
          'fineEnabled': enabled,
          'paymentInfo': _text(info, 1000, required: true),
        };
        _audit(d, a, 'Atur kebijakan denda', 'settings');
      });
  Future<Directory> _proofDir() async {
    final root =
    await (documentsDirectory?.call() ??
        getApplicationDocumentsDirectory());
    final dir = Directory('${root.path}/pustaka_bukti');
    await dir.create(recursive: true);
    return dir;
  }

  Future<void> uploadProof(
      String loanId,
      String sourcePath,
      ) => _serial(() async {
    final a = await _actor();
    final d = await _read();
    final loan = _find(d, 'loans', loanId);
    if (loan['borrower'] != a['id'] ||
        loan['status'] != 'returned' ||
        loan['paid'] == true ||
        fine(loan) <= 0) {
      throw Exception(
        'Bukti hanya untuk denda final milik Anda yang belum lunas.',
      );
    }
    final old = _rows(d, 'payments').where((p) => p['loan'] == loanId).toList();
    if (old.any((p) => p['status'] == 'pending')) {
      throw Exception('Bukti sebelumnya masih menunggu verifikasi.');
    }
    if (old.length >= 10) {
      throw Exception('Batas 10 upaya bukti tercapai. Hubungi Admin.');
    }
    final file = File(sourcePath);
    final length = await file.length();
    if (length < 4 || length > 5 * 1024 * 1024) {
      throw Exception('Bukti JPG/PNG/PDF maksimal 5 MB.');
    }
    final handle = await file.open();
    late List<int> bytes;
    try {
      bytes = await handle.read(8);
    } finally {
      await handle.close();
    }
    String? ext;
    if (bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff) {
      ext = 'jpg';
    }
    if (bytes.length >= 8 &&
        bytes[0] == 137 &&
        bytes[1] == 80 &&
        bytes[2] == 78 &&
        bytes[3] == 71 &&
        bytes[4] == 13 &&
        bytes[5] == 10 &&
        bytes[6] == 26 &&
        bytes[7] == 10) {
      ext = 'png';
    }
    if (bytes[0] == 37 && bytes[1] == 80 && bytes[2] == 68 && bytes[3] == 70) {
      ext = 'pdf';
    }
    if (ext == null) {
      throw Exception(
        'Isi file harus JPG/PNG/PDF asli, bukan sekadar mengganti ekstensi.',
      );
    }
    final dir = await _proofDir();
    int total = 0;
    await for (final entry in dir.list()) {
      if (entry is File) {
        total += await entry.length();
      }
    }
    if (total + length > 100 * 1024 * 1024) {
      throw Exception(
        'Penyimpanan bukti mencapai batas 100 MB. Hubungi pengelola; jangan clear data.',
      );
    }
    final id = _id(d, 'p');
    final name = '$id.$ext';
    final target = File('${dir.path}/$name');
    bool saved = false;
    try {
      await file.openRead().pipe(target.openWrite());
      if (await target.length() != length) {
        throw Exception('Penyalinan bukti tidak lengkap.');
      }
      _rows(d, 'payments').add({
        'id': id,
        'loan': loanId,
        'owner': a['id'],
        'amount': fine(loan),
        'proof': name,
        'status': 'pending',
        'reason': '',
        'created': now().toIso8601String(),
      });
      _audit(d, a, 'Unggah bukti', id);
      await _notifyAdmins(
        d,
        'Bukti pembayaran denda ${loan['title']} menunggu verifikasi.',
        loan: loanId,
      );
      await _save(d, a);
      saved = true;
    } finally {
      if (!saved && await target.exists()) {
        await target.delete();
      }
    }
  });
  Future<void> verifyPayment(String id, bool approve, String reason) => _write((
      d,
      a,
      ) async {
    _requireAdmin(a);
    final payment = _find(d, 'payments', id);
    final loan = _find(d, 'loans', payment['loan'] as String);
    if (payment['status'] != 'pending' ||
        loan['paid'] == true ||
        loan['status'] != 'returned' ||
        payment['amount'] != fine(loan)) {
      throw Exception('Pembayaran/status tagihan sudah berubah.');
    }
    payment['status'] = approve ? 'approved' : 'rejected';
    payment['reason'] = _text(reason, 500, required: !approve);
    payment['verifiedBy'] = a['id'];
    payment['verifiedAt'] = now().toIso8601String();
    if (approve) {
      loan['paid'] = true;
    }
    _audit(d, a, approve ? 'Verifikasi lunas' : 'Tolak bukti', id);
    _notice(
      d,
      loan['borrower'] as int,
      'Bukti denda ${loan['title']}: ${approve ? 'LUNAS' : 'ditolak'}. ${payment['reason']}',
      loan: loan['id'] as String,
    );
  });
  Future<String> proofPath(String id) async {
    final a = await _actor();
    final d = await _read();
    final payment = _find(d, 'payments', id);
    if (!_admin(a) && payment['owner'] != a['id']) {
      throw Exception('Tidak berhak melihat bukti akun lain.');
    }
    final name = payment['proof'] as String;
    if (!RegExp(r'^p\d+\.(jpg|png|pdf)$').hasMatch(name)) {
      throw Exception('Nama berkas bukti tidak valid.');
    }
    final path = '${(await _proofDir()).path}/$name';
    if (!await File(path).exists()) {
      throw Exception('Bukti tidak ditemukan pada penyimpanan.');
    }
    return path;
  }

  Future<void> markRead() => _write((d, a) async {
    for (final n in _rows(
      d,
      'notices',
    ).where((n) => n['recipient'] == a['id'])) {
      n['read'] = true;
    }
  });
  String _pickupCode(Map d) {
    final random = Random.secure();
    for (var attempt = 0; attempt < 10; attempt++) {
      final code = List.generate(
        8,
            (_) => 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'[random.nextInt(32)],
      ).join();
      if (!_rows(d, 'loans').any((l) => l['pickupCode'] == code)) return code;
    }
    throw Exception('Tidak dapat membuat kode unik. Coba lagi.');
  }

  Future<void> readyLoan(String id) => _write((d, a) async {
    _requireAdmin(a);
    final l = _find(d, 'loans', id);
    if (l['status'] != 'approved')
      throw Exception('Pinjaman harus disetujui dahulu.');
    l['status'] = 'ready';
    l['readyAt'] = now().toIso8601String();
    _audit(d, a, 'Siap diambil', id);
    _notice(
      d,
      l['borrower'] as int,
      'Buku ${l['title']} siap diambil. Tunjukkan kode ${l['pickupCode']} kepada petugas.',
      loan: id,
    );
  });
  Future<void> collectLoan(String id, String code) => _write((d, a) async {
    _requireAdmin(a);
    final l = _find(d, 'loans', id);
    if (l['status'] != 'ready' || l['pickupCode'] != code.trim().toUpperCase())
      throw Exception('Kode/status pengambilan tidak sesuai.');
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(CampusAuthApi.storageKey);
    final users = raw == null
        ? []
        : ((jsonDecode(raw) as Map)['users'] as List);
    if (!users.any(
          (u) => u['id'] == l['borrower'] && u['active'] == 1 && u['approved'] == 1,
    ))
      throw Exception('Akun peminjam sudah tidak aktif.');
    l['status'] = 'borrowed';
    l['borrowedAt'] = now().toIso8601String();
    final today = DateTime(now().year, now().month, now().day);
    l['due'] = pustakaDate(
      today.add(Duration(days: l['loanDays'] as int? ?? 7)),
    );
    l['beforeNid'] = _nid(d);
    l['dueNid'] = _nid(d);
    l['lateNid'] = _nid(d);
    _audit(d, a, 'Serahkan buku dengan kode', id);
    _notice(
      d,
      l['borrower'] as int,
      'Buku ${l['title']} diserahkan. Batas pengembalian ${l['due']}.',
      loan: id,
    );
  });
  Future<void> releaseReservation(String id, String reason) =>
      _write((d, a) async {
        _requireAdmin(a);
        final l = _find(d, 'loans', id);
        if (!['approved', 'ready'].contains(l['status']))
          throw Exception('Hanya reservasi sebelum pengambilan dapat dilepas.');
        l['status'] = 'cancelled';
        l['reason'] = _text(reason, 500, required: true);
        _audit(d, a, 'Lepas reservasi', id);
        _notice(
          d,
          l['borrower'] as int,
          'Reservasi ${l['title']} dibatalkan petugas. ${l['reason']}',
          loan: id,
        );
      });
  Future<void> requestExtension(String id) => _write((d, a) async {
    final l = _find(d, 'loans', id);
    if (l['borrower'] != a['id'] || l['status'] != 'borrowed')
      throw Exception('Hanya peminjam buku aktif dapat meminta perpanjangan.');
    if (pustakaLateDays(l['due'] as String, now()) > 0)
      throw Exception('Buku sudah terlambat. Hubungi petugas.');
    if (l['extensionStatus'] == 'pending')
      throw Exception('Perpanjangan masih menunggu.');
    if ((l['extensionCount'] as int? ?? 0) >= 2)
      throw Exception('Maksimal dua perpanjangan per pinjaman.');
    l['extensionStatus'] = 'pending';
    l['extensionRequestedAt'] = now().toIso8601String();
    _audit(d, a, 'Ajukan perpanjangan', id);
    await _notifyAdmins(
      d,
      'Perpanjangan ${l['title']} oleh ${l['borrowerName']}.',
      loan: id,
    );
    _notice(
      d,
      l['borrower'] as int,
      'Permintaan perpanjangan ${l['title']} dikirim.',
      loan: id,
    );
  });
  Future<void> reviewExtension(
      String id,
      bool approve, {
        DateTime? due,
        String reason = '',
      }) => _write((d, a) async {
    _requireAdmin(a);
    final l = _find(d, 'loans', id);
    if (l['status'] != 'borrowed' || l['extensionStatus'] != 'pending')
      throw Exception('Permintaan perpanjangan tidak aktif.');
    final previous = l['due'];
    if (approve) {
      if (pustakaLateDays(l['due'] as String, now()) > 0)
        throw Exception(
          'Buku sudah terlambat; jangan menghapus denda dengan perpanjangan.',
        );
      if (_rows(d, 'loans').any(
            (q) =>
        q['item'] == l['item'] &&
            q['borrower'] != l['borrower'] &&
            q['status'] == 'requested',
      ))
        throw Exception('Ada peminjam lain menunggu buku ini.');
      if ((l['extensionCount'] as int? ?? 0) >= 2)
        throw Exception('Batas perpanjangan tercapai.');
      final old = DateTime.parse(l['due'] as String);
      final next = due == null ? old : DateTime(due.year, due.month, due.day);
      if (!next.isAfter(old) || next.isAfter(old.add(const Duration(days: 30))))
        throw Exception('Perpanjangan 1–30 hari sesudah tenggat lama.');
      l['due'] = pustakaDate(next);
      l['extensionCount'] = (l['extensionCount'] as int? ?? 0) + 1;
      l['beforeNid'] = _nid(d);
      l['dueNid'] = _nid(d);
      l['lateNid'] = _nid(d);
      // Previous reminder IDs are no longer emitted; native sync replaces plans.
      for (final n in _rows(d, 'notices')) {
        if (n['unique'] == '${id}_due' || n['unique'] == '${id}_late') {
          n['unique'] = '${n['unique']}_extension_${l['extensionCount']}';
          n['osAt'] = 0;
        }
      }
    }
    l['extensionStatus'] = approve ? 'approved' : 'rejected';
    l['extensionReason'] = _text(reason, 500, required: !approve);
    final history = List<dynamic>.from(l['extensions'] as List? ?? []);
    history.add({
      'oldDue': previous,
      'newDue': l['due'],
      'approved': approve,
      'reason': l['extensionReason'],
      'at': now().toIso8601String(),
      'by': a['id'],
    });
    l['extensions'] = history;
    _audit(d, a, 'Putuskan perpanjangan', id);
    _notice(
      d,
      l['borrower'] as int,
      'Perpanjangan ${l['title']} ${approve ? 'disetujui' : 'ditolak'}. Batas ${l['due']}. ${l['extensionReason']}',
      loan: id,
    );
  });
  Future<void> saveBook({
    String? id,
    required Map<String, String> input,
    required int copies,
  }) => _write((d, a) async {
    _requireAdmin(a);
    final title = _text(input['title'] ?? '', 200, required: true);
    if (copies < 0 || copies > 999) throw Exception('Stok harus 0–999.');
    final year = input['year'] ?? '';
    if (year.isNotEmpty &&
        (int.tryParse(year) == null ||
            int.parse(year) < 1500 ||
            int.parse(year) > now().year + 1))
      throw Exception('Tahun terbit tidak valid.');
    final isbn = (input['isbn'] ?? '')
        .replaceAll(RegExp(r'[-\s]'), '')
        .toUpperCase();
    if (isbn.isNotEmpty && !RegExp(r'^(\d{13}|\d{9}[\dX])$').hasMatch(isbn))
      throw Exception('ISBN harus 10 atau 13 karakter.');
    if (isbn.isNotEmpty &&
        _rows(d, 'items').any(
              (b) =>
          b['id'] != id &&
              '${b['isbn'] ?? ''}'
                  .replaceAll(RegExp(r'[-\s]'), '')
                  .toUpperCase() ==
                  isbn &&
              b['status'] != 'archived',
        ))
      throw Exception('ISBN sudah tercatat. Edit stok koleksi tersebut.');
    final held = _rows(d, 'loans')
        .where(
          (l) =>
      l['item'] == id &&
          [
            'approved',
            'ready',
            'borrowed',
            'return_requested',
          ].contains(l['status']),
    )
        .length;
    if (copies < held)
      throw Exception(
        'Stok tidak boleh di bawah buku yang direservasi/dipinjam.',
      );
    final Map<String, dynamic> row = id == null
        ? {
      'id': _id(d, 'b'),
      'type': 'Buku',
      'source': 'Mandiri',
      'url': '',
      'owner': a['id'],
      'ownerName': a['username'],
      'created': now().toIso8601String(),
      'reason': '',
    }
        : _find(d, 'items', id);
    row.addAll({
      'title': title,
      'author': _text(input['author'] ?? '', 200),
      'year': year,
      'isbn': isbn,
      'category': _text(input['category'] ?? 'Umum', 80, required: true),
      'publisher': _text(input['publisher'] ?? '', 160),
      'shelf': _text(input['shelf'] ?? '', 80),
      'description': _text(input['description'] ?? '', 3000),
      'copies': copies,
      'status': 'approved',
      'updated': now().toIso8601String(),
    });
    if (id == null) _rows(d, 'items').add(row);
    _audit(
      d,
      a,
      id == null ? 'Tambah buku katalog' : 'Edit buku katalog',
      row['id'] as String,
    );
  });
  Future<void> setCover(String id, String sourcePath) async {
    String? copied;
    try {
      await _write((d, a) async {
        _requireAdmin(a);
        final row = _find(d, 'items', id);
        final f = File(sourcePath);
        final size = await f.length();
        if (size < 8 || size > 20 * 1024 * 1024)
          throw Exception('Sampul JPG/PNG maksimal20MB.');
        final h = await f.open();
        late List<int> bytes;
        try {
          bytes = await h.read(8);
        } finally {
          await h.close();
        }
        final jpg = bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255;
        final png =
            bytes.length >= 8 &&
                bytes.take(8).join(',') == '137,80,78,71,13,10,26,10';
        if (!jpg && !png) throw Exception('Isi sampul bukan JPG/PNG.');
        final root =
        await (documentsDirectory?.call() ??
            getApplicationDocumentsDirectory());
        final dir = Directory('${root.path}/pustaka_covers');
        await dir.create(recursive: true);
        copied =
        '${dir.path}/${id}_${now().microsecondsSinceEpoch}.${jpg ? 'jpg' : 'png'}';
        await f.copy(copied!);
        row['cover'] = copied;
        _audit(d, a, 'Ubah sampul', id);
      });
    } catch (_) {
      if (copied != null && await File(copied!).exists())
        await File(copied!).delete();
      rethrow;
    }
  }

  Future<List<Map<String, int>>> reminders() => _serial(() async {
    await _actor();
    final d = await _read();
    final output = <Map<String, int>>[];
    final current = now();
    for (final l in _rows(
      d,
      'loans',
    ).where((l) => ['borrowed', 'return_requested'].contains(l['status']))) {
      final due = DateTime.parse(l['due'] as String);
      final dueTime = DateTime(due.year, due.month, due.day, 9);
      for (final pair in [
        if (l['beforeNid'] is int)
          [l['beforeNid'], dueTime.subtract(const Duration(days: 1))],
        [l['dueNid'], dueTime],
        [l['lateNid'], dueTime.add(const Duration(days: 1))],
      ]) {
        final at = pair[1] as DateTime;
        if (at.isAfter(current)) {
          output.add({'id': pair[0] as int, 'at': at.millisecondsSinceEpoch});
        }
      }
    }
    for (final n in _rows(d, 'notices').where(
          (n) =>
      n['read'] != true &&
          (n['osAt'] as int) > current.millisecondsSinceEpoch,
    )) {
      output.add({'id': n['osId'] as int, 'at': n['osAt'] as int});
    }
    output.sort((a, b) => a['at']!.compareTo(b['at']!));
    return output.take(100).toList();
  });
}
