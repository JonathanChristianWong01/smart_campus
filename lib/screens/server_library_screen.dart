import 'dart:io';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:open_filex/open_filex.dart';

import '../services/server_account_service.dart';

typedef RowData = Map<String, dynamic>;
String _label(dynamic s) =>
    const {
      'requested': 'Menunggu persetujuan',
      'approved': 'Disetujui',
      'ready': 'Siap diambil',
      'borrowed': 'Dipinjam',
      'return_requested': 'Menunggu konfirmasi kembali',
      'returned': 'Dikembalikan',
      'cancelled': 'Dibatalkan',
      'rejected': 'Ditolak',
      'pending': 'Menunggu verifikasi',
    }['$s'] ??
        '$s';
String _money(dynamic value) => 'Rp ${value ?? 0}';

class ServerLibraryScreen extends StatefulWidget {
  const ServerLibraryScreen({super.key, required this.api});
  final ServerAccountService api;
  @override
  State<ServerLibraryScreen> createState() => _ServerLibraryScreenState();
}

class _ServerLibraryScreenState extends State<ServerLibraryScreen> {
  static const navy = Color(0xff102743);
  bool busy = false, available = false, includeArchived = false;
  String error = '', tab = 'Katalog', query = '';
  int? category;
  List<RowData> books = [],
      categories = [],
      loans = [],
      notices = [],
      audits = [];
  final Map<int, String> knownBooks = {};
  String bookTitle(dynamic id) =>
      knownBooks[(id as num).toInt()] ?? 'Buku #$id';
  RowData settings = {}, report = {};
  RowData? book, loan;
  List<RowData> covers = [], extensions = [], proofs = [];
  File? coverImage;
  late final String scope;
  bool get admin => widget.api.user?['role'] == 'admin';
  int get uid => (widget.api.user?['id'] as num).toInt();
  List<RowData> rows(dynamic v) =>
      (v as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  void checkSession() {
    if (widget.api.learningScope != scope)
      throw Exception('Akun server berubah. Tutup Pustaka dan login ulang.');
  }

  @override
  void initState() {
    super.initState();
    scope = widget.api.learningScope;
    load();
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      checkSession();
      await task();
    } catch (e) {
      if (mounted)
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<List<RowData>> all(String path) async {
    final result = <RowData>[];
    for (var page = 1; page <= 100; page++) {
      final v = await widget.api.call(
        'GET',
        '$path${path.contains('?') ? '&' : '?'}page=$page',
      );
      checkSession();
      result.addAll(rows(v['data']));
      if (page >= (v['last_page'] as num).toInt()) return result;
    }
    throw Exception(
      'Lebih dari 100 halaman. Persempit filter / hubungi pengelola.',
    );
  }

  Future<void> fetch() async {
    final cat = rows(
      (await widget.api.call('GET', '/library/categories'))['data'],
    );
    final st = Map<String, dynamic>.from(
      (await widget.api.call('GET', '/library/settings'))['data'] as Map,
    );
    final b = await all(
      '/library/books?search=${Uri.encodeQueryComponent(query)}${category == null ? '' : '&category_id=$category'}${available ? '&available=1' : ''}${admin && includeArchived ? '&archived=1' : ''}',
    );
    final l = await all('/library/loans');
    final n = await all('/library/notices');
    RowData r = {};
    List<RowData> a = [];
    if (admin) {
      r = Map<String, dynamic>.from(
        (await widget.api.call('GET', '/library/report'))['data'] as Map,
      );
      a = rows(
        (await widget.api.call('GET', '/library/audits?page=1'))['data'],
      );
    }
    RowData? bd, ld;
    List<RowData> c = [], e = [], p = [];
    if (book != null) {
      final v = await widget.api.call('GET', '/library/books/${book!['id']}');
      bd = Map<String, dynamic>.from(v['data'] as Map);
      c = rows(v['covers']);
    }
    if (loan != null) {
      final v = await widget.api.call('GET', '/library/loans/${loan!['id']}');
      ld = Map<String, dynamic>.from(v['data'] as Map);
      e = rows(v['extensions']);
      p = rows(v['proofs']);
    }
    checkSession();
    if (!mounted) return;
    setState(() {
      categories = cat;
      settings = st;
      books = b;
      for (final item in b) {
        knownBooks[(item['id'] as num).toInt()] = '${item['title']}';
      }
      loans = l;
      notices = n;
      report = r;
      audits = a;
      if (book != null) {
        book = bd;
        covers = c;
      }
      if (loan != null) {
        loan = ld;
        extensions = e;
        proofs = p;
      }
    });
  }

  Future<void> afterWrite() async {
    try {
      await fetch();
    } catch (e) {
      throw Exception(
        'Perubahan sudah diterima server, tetapi refresh gagal. Jangan kirim ulang sebelum memeriksa status. $e',
      );
    }
  }

  Future<void> load() => run(fetch);
  Future<void> write(String method, String path, RowData data) => run(() async {
    await widget.api.libraryWrite(method, path, data);
    await afterWrite();
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Perubahan tersimpan di server.')),
      );
  });
  Future<Map<String, String>?> form(
      String title,
      Map<String, String> values,
      Map<String, String> labels, {
        Map<String, Map<String, String>> choices = const {},
      }) async {
    final controls = {
      for (final e in values.entries)
        e.key: TextEditingController(text: e.value),
    };
    final selected = Map<String, String>.from(values);
    try {
      return await showDialog<Map<String, String>>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final key in values.keys)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: choices.containsKey(key)
                            ? DropdownButtonFormField<String>(
                          initialValue:
                          choices[key]!.containsKey(selected[key])
                              ? selected[key]
                              : null,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: labels[key] ?? key,
                            border: const OutlineInputBorder(),
                          ),
                          items: choices[key]!.entries
                              .map(
                                (e) => DropdownMenuItem(
                              value: e.key,
                              child: Text(
                                e.value,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                              .toList(),
                          onChanged: (v) =>
                              update(() => selected[key] = v ?? ''),
                        )
                            : TextField(
                          controller: controls[key],
                          maxLength:
                          [
                            'description',
                            'payment_info',
                          ].contains(key)
                              ? 2000
                              : 300,
                          minLines:
                          [
                            'description',
                            'reason',
                            'payment_info',
                          ].contains(key)
                              ? 3
                              : 1,
                          maxLines:
                          [
                            'description',
                            'reason',
                            'payment_info',
                          ].contains(key)
                              ? 5
                              : 1,
                          decoration: InputDecoration(
                            labelText: labels[key] ?? key,
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, {
                  for (final key in values.keys)
                    key: choices.containsKey(key)
                        ? selected[key] ?? ''
                        : controls[key]!.text.trim(),
                }),
                child: const Text('Simpan'),
              ),
            ],
          ),
        ),
      );
    } finally {
      // Dialog route may animate while its TextFields still reference controllers.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      for (final c in controls.values) c.dispose();
    }
  }

  Future<void> bookForm([RowData? item]) async {
    if (categories
        .where((c) => c['active'] == true || c['active'] == 1)
        .isEmpty) {
      setState(() => error = 'Buat kategori aktif melalui Pengelolaan dahulu.');
      return;
    }
    final cats = {
      for (final c in categories.where(
            (c) => c['active'] == true || c['active'] == 1,
      ))
        '${c['id']}': '${c['name']}',
    };
    final v = await form(
      item == null ? 'Tambah buku' : 'Edit buku',
      {
        'category_id': '${item?['category_id'] ?? cats.keys.first}',
        'title': '${item?['title'] ?? ''}',
        'author': '${item?['author'] ?? ''}',
        'isbn': '${item?['isbn'] ?? ''}',
        'publisher': '${item?['publisher'] ?? ''}',
        'year': '${item?['year'] ?? ''}',
        'shelf': '${item?['shelf'] ?? ''}',
        'description': '${item?['description'] ?? ''}',
        'copies': '${item?['copies'] ?? 1}',
      },
      {
        'category_id': 'Kategori',
        'title': 'Judul',
        'author': 'Penulis',
        'isbn': 'ISBN tanpa spasi/hyphen (opsional)',
        'publisher': 'Penerbit',
        'year': 'Tahun (opsional)',
        'shelf': 'Rak',
        'description': 'Ringkasan',
        'copies': 'Total eksemplar (bukan stok tersedia)',
      },
      choices: {'category_id': cats},
    );
    if (v == null || !mounted) return;
    await run(() async {
      final d = <String, dynamic>{
        ...v,
        'category_id': int.parse(v['category_id']!),
        'copies': int.parse(v['copies']!),
        'year': v['year']!.isEmpty ? null : int.parse(v['year']!),
        'isbn': v['isbn']!.isEmpty ? null : v['isbn'],
        'archived': false,
      };
      await widget.api.libraryWrite(
        item == null ? 'POST' : 'PUT',
        '/library/books${item == null ? '' : '/${item['id']}'}',
        d,
      );
      await afterWrite();
    });
  }

  Future<void> categoryForm([RowData? item]) async {
    final v = await form(
      'Kategori',
      {
        'name': '${item?['name'] ?? ''}',
        'active':
        '${item?['active'] == false || item?['active'] == 0 ? '0' : '1'}',
      },
      {'name': 'Nama kategori', 'active': 'Status'},
      choices: {
        'active': {'1': 'Aktif', '0': 'Nonaktif'},
      },
    );
    if (v != null && mounted)
      await write(
        item == null ? 'POST' : 'PUT',
        '/library/categories${item == null ? '' : '/${item['id']}'}',
        {'name': v['name'], 'active': v['active'] == '1'},
      );
  }

  Future<void> policy() async {
    final v = await form(
      'Kebijakan pinjam & denda',
      {
        'loan_days': '${settings['loan_days'] ?? 7}',
        'fine_rate': '${settings['fine_rate'] ?? 0}',
        'timezone': '${settings['timezone'] ?? 'Asia/Makassar'}',
        'payment_info': '${settings['payment_info'] ?? ''}',
      },
      {
        'loan_days': 'Durasi standar 1–60 hari',
        'fine_rate': 'Denda Rupiah per hari (0 = tanpa denda)',
        'timezone': 'Zona waktu',
        'payment_info': 'Informasi pembayaran manual',
      },
      choices: {
        'timezone': {
          'Asia/Makassar': 'WITA',
          'Asia/Jakarta': 'WIB',
          'Asia/Jayapura': 'WIT',
        },
      },
    );
    if (v != null && mounted)
      await run(() async {
        await widget.api.libraryWrite('PUT', '/library/settings', {
          'loan_days': int.parse(v['loan_days']!),
          'fine_rate': int.parse(v['fine_rate']!),
          'timezone': v['timezone'],
          'payment_info': v['payment_info'],
        });
        await afterWrite();
      });
  }

  Future<void> transition(String action) async {
    final id = loan!['id'];
    RowData extra = {};
    if (['reject', 'release'].contains(action)) {
      final v = await form(
        'Alasan tindakan',
        {'reason': ''},
        {'reason': 'Alasan wajib'},
      );
      if (v == null) return;
      extra = v;
    } else if (action == 'approve') {
      final v = await form(
        'Setujui reservasi',
        {'loan_days': '${settings['loan_days'] ?? 7}'},
        {'loan_days': 'Durasi 1–60 hari, dimulai saat buku diambil'},
      );
      if (v == null) return;
      final days = int.tryParse(v['loan_days'] ?? '');
      if (days == null) {
        if (mounted) setState(() => error = 'Durasi harus angka.');
        return;
      }
      extra = {'loan_days': days};
    } else if (action == 'collect') {
      final v = await form(
        'Serahkan buku',
        {'code': ''},
        {'code': 'Kode yang ditunjukkan peminjam'},
      );
      if (v == null) return;
      extra = v;
    } else if (action == 'return') {
      final v = await form(
        'Konfirmasi kembali',
        {'returned_date': ''},
        {'returned_date': 'Tanggal aktual YYYY-MM-DD; kosong = hari ini'},
      );
      if (v == null) return;
      if (v['returned_date']!.isNotEmpty) extra = v;
    } else {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Konfirmasi'),
          content: Text(
            action == 'cancel' ? 'Batalkan pengajuan/reservasi?' : 'Ajukan pengembalian? Denda berhenti setelah petugas mengonfirmasi tanggal aktual.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Lanjut'),
            ),
          ],
        ),
      );
      if (yes != true) return;
    }
    if (mounted)
      await write('POST', '/library/loans/$id/transition', {
        'action': action,
        ...extra,
      });
  }

  Future<void> reviewExtension(RowData e, bool approve) async {
    final v = await form(
      approve ? 'Setujui perpanjangan' : 'Tolak perpanjangan',
      approve ? {'new_due': ''} : {'reason': ''},
      approve
          ? {
        'new_due':
        'Tenggat baru YYYY-MM-DD (1–30 hari setelah tenggat lama)',
      }
          : {'reason': 'Alasan wajib'},
    );
    if (v != null && mounted)
      await write('PATCH', '/library/extensions/${e['id']}', {
        'approve': approve,
        ...v,
      });
  }

  Future<void> upload(String kind) async {
    final target = kind == 'cover' ? book!['id'] : loan!['id'];
    await run(() async {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: kind == 'cover'
            ? ['jpg', 'jpeg', 'png']
            : ['jpg', 'jpeg', 'png', 'pdf'],
      );
      final path = picked?.files.single.path;
      if (path == null) return;
      await widget.api.uploadLibrary(kind, (target as num).toInt(), File(path));
      await afterWrite();
    });
  }

  Future<void> openFile(RowData meta, {bool image = false}) => run(() async {
    final file = await widget.api.downloadLibrary(meta);
    checkSession();
    if (image) {
      if (mounted) setState(() => coverImage = file);
    } else {
      final result = await OpenFilex.open(file.path);
      if (result.type != ResultType.done) throw Exception(result.message);
    }
  });
  Future<void> proofReview(RowData p, bool approve) async {
    final v = await form(
      approve ? 'Verifikasi dana diterima' : 'Tolak bukti',
      approve ? {'amount': ''} : {'reason': ''},
      approve
          ? {'amount': 'Nominal dana benar-benar diterima (Rupiah)'}
          : {'reason': 'Alasan wajib'},
    );
    if (v != null && mounted)
      await run(() async {
        await widget.api.libraryWrite('PATCH', '/library/proofs/${p['id']}', {
          'approve': approve,
          if (approve) 'amount': int.parse(v['amount']!),
          if (!approve) 'reason': v['reason'],
        });
        await afterWrite();
      });
  }

  Widget button(String label, VoidCallback action, {IconData? icon}) => Padding(
    padding: const EdgeInsets.only(right: 8, bottom: 8),
    child: OutlinedButton.icon(
      onPressed: busy ? null : action,
      icon: Icon(icon ?? Icons.chevron_right, size: 18),
      label: Text(label),
    ),
  );
  Widget card(List<Widget> children) => Card(
    margin: const EdgeInsets.only(bottom: 16),
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
  Widget title(String value) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      value,
      style: const TextStyle(
        fontWeight: FontWeight.w700,
        fontSize: 20,
        color: navy,
      ),
    ),
  );
  Widget loanTile(RowData l) => Card(
    child: ListTile(
      title: Text('${bookTitle(l['book_id'])} • Pinjaman #${l['id']}'),
      subtitle: Text(
        '${_label(l['status'])}\nTenggat: ${l['due_date'] ?? 'Belum diserahkan'}${admin ? ' • Akun #${l['borrower_id']}' : ''}',
      ),
      isThreeLine: true,
      trailing: const Icon(Icons.chevron_right),
      onTap: busy
          ? null
          : () {
        setState(() {
          loan = l;
          book = null;
          extensions = [];
          proofs = [];
        });
        load();
      },
    ),
  );
  List<Widget> bookView() {
    final b = book!;
    return [
      title('${b['title']}'),
      card([
        if (coverImage != null)
          Image.file(
            coverImage!,
            height: 220,
            cacheWidth: 700,
            fit: BoxFit.contain,
            errorBuilder: (_, e, s) =>
            const Text('Sampul tidak dapat ditampilkan.'),
          ),
        Text('${b['author']}', style: const TextStyle(fontSize: 16)),
        const SizedBox(height: 12),
        Text(
          'ISBN: ${b['isbn'] ?? '-'}\nPenerbit: ${b['publisher'] ?? '-'}\nTahun: ${b['year'] ?? '-'}\nRak: ${b['shelf'] ?? '-'}\nKategori: ${categories.where((c) => c['id'] == b['category_id']).map((c) => c['name']).join(', ')}',
        ),
        const SizedBox(height: 12),
        Text(
          '${b['description'] ?? 'Belum ada ringkasan.'}',
          style: const TextStyle(height: 1.5),
        ),
        const SizedBox(height: 16),
        Text(
          'Tersedia ${b['available']} / total ${b['copies']} eksemplar',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Wrap(
          children: [
            if (covers.isNotEmpty)
              button(
                'Tampilkan sampul',
                    () => openFile(covers.first, image: true),
              ),
            if (b['archived'] != true &&
                b['archived'] != 1 &&
                (b['available'] as num? ?? 0) > 0)
              button(
                'Ajukan pinjam',
                    () => write('POST', '/library/loans', {'book_id': b['id']}),
              ),
            if (admin) ...[
              button(
                b['archived'] == true || b['archived'] == 1
                    ? 'Edit & aktifkan kembali'
                    : 'Edit buku',
                    () => bookForm(b),
              ),
              button('Unggah sampul', () => upload('cover')),
              if (b['archived'] != true && b['archived'] != 1)
                button('Arsipkan', () => archive(b)),
            ],
          ],
        ),
      ]),
    ];
  }

  Future<void> archive(RowData b) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Arsipkan koleksi?'),
        content: const Text(
          'Riwayat tetap disimpan. Buku dengan transaksi aktif tidak dapat diarsipkan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Arsipkan'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await run(() async {
      await widget.api.libraryWrite('PUT', '/library/books/${b['id']}', {
        for (final k in [
          'category_id',
          'title',
          'author',
          'isbn',
          'publisher',
          'year',
          'shelf',
          'description',
          'copies',
        ])
          k: b[k],
        'archived': true,
      });
      book = null;
      coverImage = null;
      await afterWrite();
    });
  }

  List<Widget> loanView() {
    final l = loan!;
    final own = l['borrower_id'] == uid;
    return [
      title('Pinjaman #${l['id']}'),
      card([
        Text('${bookTitle(l['book_id'])} • Akun #${l['borrower_id']}'),
        const SizedBox(height: 12),
        Text(
          _label(l['status']),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        if (['approved', 'ready'].contains(l['status'])) ...[
          const SizedBox(height: 12),
          SelectableText(
            'Kode: ${l['pickup_code']}',
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
            ),
          ),
          Text('Durasi ${l['loan_days']} hari dimulai saat diserahkan.'),
        ],
        const SizedBox(height: 12),
        Text(
          'Tenggat: ${l['due_date'] ?? 'Belum diserahkan'}\nKembali: ${l['returned_date'] ?? '-'}\nTerlambat: ${l['late_days'] ?? 0} hari\n${l['final_fine'] == null ? 'Estimasi denda' : 'Denda final'}: ${_money(l['fine'])}\nDibayar: ${_money(l['paid'])}\nSisa: ${_money(l['outstanding'])}',
        ),
        if (l['reason'] != null) Text('Alasan: ${l['reason']}'),
        const SizedBox(height: 16),
        Wrap(
          children: [
            if (admin && l['status'] == 'requested') ...[
              button('Setujui', () => transition('approve')),
              button('Tolak', () => transition('reject')),
            ],
            if (admin && l['status'] == 'approved')
              button('Tandai siap diambil', () => transition('ready')),
            if (admin && l['status'] == 'ready')
              button('Verifikasi & serahkan', () => transition('collect')),
            if (admin && ['approved', 'ready'].contains(l['status']))
              button('Lepas reservasi', () => transition('release')),
            if (own && ['requested', 'approved', 'ready'].contains(l['status']))
              button('Batalkan', () => transition('cancel')),
            if (own && l['status'] == 'borrowed') ...[
              button('Ajukan kembali', () => transition('request_return')),
              if ((l['late_days'] as num? ?? 0) == 0 &&
                  (l['extension_count'] as num? ?? 0) < 2 &&
                  !extensions.any((e) => e['status'] == 'pending'))
                button(
                  'Ajukan perpanjangan',
                      () =>
                      write('POST', '/library/loans/${l['id']}/extensions', {}),
                ),
            ],
            if (admin && ['borrowed', 'return_requested'].contains(l['status']))
              button('Konfirmasi kembali', () => transition('return')),
            if (own &&
                l['status'] == 'returned' &&
                (l['outstanding'] as num? ?? 0) > 0 &&
                !proofs.any((p) => p['status'] == 'pending'))
              button('Unggah bukti pembayaran', () => upload('proof')),
          ],
        ),
      ]),
      if ('${settings['payment_info'] ?? ''}'.isNotEmpty)
        card([
          title('Informasi pembayaran'),
          Text('${settings['payment_info']}'),
          const Text('Upload bukti tidak otomatis menyatakan lunas.'),
        ]),
      if (extensions.isNotEmpty) title('Riwayat perpanjangan'),
      for (final e in extensions)
        card([
          Text(
            '${_label(e['status'])} • ${e['old_due']} → ${e['new_due'] ?? '-'}',
          ),
          if (e['reason'] != null) Text('${e['reason']}'),
          if (admin && e['status'] == 'pending')
            Wrap(
              children: [
                button('Setujui', () => reviewExtension(e, true)),
                button('Tolak', () => reviewExtension(e, false)),
              ],
            ),
        ]),
      if (proofs.isNotEmpty) title('Bukti pembayaran'),
      for (final p in proofs)
        card([
          Text(
            'Bukti #${p['id']} • ${_label(p['status'])} • ${_money(p['amount'])}',
          ),
          if (p['reason'] != null) Text('${p['reason']}'),
          Wrap(
            children: [
              button('Unduh / buka', () => openFile(p)),
              if (admin && p['status'] == 'pending') ...[
                button('Verifikasi nominal', () => proofReview(p, true)),
                button('Tolak', () => proofReview(p, false)),
              ],
            ],
          ),
        ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final active = loans
        .where(
          (l) => [
        'requested',
        'approved',
        'ready',
        'borrowed',
        'return_requested',
      ].contains(l['status']),
    )
        .toList();
    final history = loans
        .where(
          (l) => ['returned', 'cancelled', 'rejected'].contains(l['status']),
    )
        .toList();
    return ColoredBox(
      color: const Color(0xfff3f6fa),
      child: RefreshIndicator(
        onRefresh: load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1000),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: navy,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pustaka Kampus',
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          SizedBox(height: 8),
                          Text(
                            'Katalog & peminjaman • Database server',
                            style: TextStyle(color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Data akun server. Transaksi lokal lama tetap terpisah.',
                      style: TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 16),
                    if (busy) const LinearProgressIndicator(),
                    if (error.isNotEmpty)
                      card([
                        Text(
                          error,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                        const Text(
                          'Jika koneksi putus saat menyimpan, muat ulang dan cek status sebelum mengulang. Retry dengan isi sama pada sesi ini memakai request_key yang sama.',
                        ),
                        button('Muat ulang', load),
                      ]),
                    if (book != null || loan != null) ...[
                      Align(
                        alignment: Alignment.centerLeft,
                        child: button('Kembali ke daftar', () {
                          setState(() {
                            book = null;
                            loan = null;
                            coverImage = null;
                          });
                          load();
                        }, icon: Icons.arrow_back),
                      ),
                      if (book != null) ...bookView(),
                      if (loan != null) ...loanView(),
                    ] else ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final name in [
                            'Katalog',
                            'Pinjaman',
                            'Riwayat',
                            'Notifikasi',
                            if (admin) 'Pengelolaan',
                          ])
                            ChoiceChip(
                              label: Text(
                                name == 'Pinjaman'
                                    ? (admin ? 'Transaksi' : 'Pinjaman Saya')
                                    : name == 'Notifikasi'
                                    ? 'Notifikasi (${notices.where((n) => n['read_at'] == null).length})'
                                    : name,
                              ),
                              selected: tab == name,
                              onSelected: busy
                                  ? null
                                  : (_) {
                                setState(() => tab = name);
                                load();
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      if (tab == 'Katalog') ...[
                        TextFormField(
                          initialValue: query,
                          onFieldSubmitted: (v) {
                            setState(() => query = v.trim());
                            load();
                          },
                          decoration: const InputDecoration(
                            labelText: 'Cari judul, penulis, ISBN, kategori',
                            hintText: 'Ketik lalu tekan Enter / Cari',
                            prefixIcon: Icon(Icons.search),
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<int>(
                          initialValue: category,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Kategori',
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            const DropdownMenuItem<int>(
                              value: 0,
                              child: Text('Semua kategori'),
                            ),
                            for (final c in categories)
                              DropdownMenuItem(
                                value: (c['id'] as num).toInt(),
                                child: Text('${c['name']}'),
                              ),
                          ],
                          onChanged: busy
                              ? null
                              : (v) {
                            setState(() => category = v == 0 ? null : v);
                            load();
                          },
                        ),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Hanya buku tersedia'),
                          value: available,
                          onChanged: busy
                              ? null
                              : (v) {
                            setState(() => available = v ?? false);
                            load();
                          },
                        ),
                        if (admin)
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Sertakan koleksi arsip'),
                            value: includeArchived,
                            onChanged: busy
                                ? null
                                : (v) {
                              setState(
                                    () => includeArchived = v ?? false,
                              );
                              load();
                            },
                          ),
                        if (query.isEmpty &&
                            category == null &&
                            !available &&
                            books.isNotEmpty) ...[
                          title('Pilihan koleksi'),
                          const Text(
                            'Diurutkan berdasarkan jumlah transaksi peminjaman.',
                          ),
                          const SizedBox(height: 12),
                        ],
                        title('Koleksi (${books.length})'),
                        if (books.isEmpty)
                          card([
                            const Text(
                              'Belum ada koleksi yang cocok. Admin dapat mengisi katalog melalui Pengelolaan.',
                            ),
                          ]),
                        for (final b in books)
                          Card(
                            child: ListTile(
                              leading: const Icon(
                                Icons.menu_book_outlined,
                                color: navy,
                                size: 32,
                              ),
                              title: Text(
                                '${b['title']}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                '${b['archived'] == true || b['archived'] == 1 ? '[ARSIP] ' : ''}${b['author']} • ${b['year'] ?? '-'}\nTersedia ${b['available']} / ${b['copies']}',
                              ),
                              isThreeLine: true,
                              trailing: const Icon(Icons.chevron_right),
                              onTap: busy
                                  ? null
                                  : () {
                                setState(() {
                                  book = b;
                                  loan = null;
                                  covers = [];
                                  coverImage = null;
                                });
                                load();
                              },
                            ),
                          ),
                        const SizedBox(height: 16),
                        card([
                          title(
                            admin
                                ? 'Ringkasan transaksi'
                                : 'Ringkasan pinjaman saya',
                          ),
                          Text(
                            '${active.length} aktif • ${history.length} selesai',
                          ),
                        ]),
                      ],
                      if (tab == 'Pinjaman') ...[
                        const Text(
                          'Persetujuan mencadangkan stok. Tenggat dimulai setelah petugas menyerahkan buku dengan verifikasi kode.',
                        ),
                        const SizedBox(height: 16),
                        if (active.isEmpty)
                          const Text('Tidak ada pinjaman aktif.'),
                        for (final l in active) loanTile(l),
                      ],
                      if (tab == 'Riwayat') ...[
                        if (history.isEmpty) const Text('Belum ada riwayat.'),
                        for (final l in history) loanTile(l),
                      ],
                      if (tab == 'Notifikasi') ...[
                        button('Muat ulang notifikasi', load),
                        if (notices.isEmpty)
                          const Text('Belum ada notifikasi.'),
                        for (final n in notices)
                          card([
                            Text('${n['message']}'),
                            Text(
                              '${n['created_at']} UTC',
                              style: const TextStyle(fontSize: 12),
                            ),
                            if (n['read_at'] == null)
                              button(
                                'Tandai dibaca',
                                    () => write(
                                  'PATCH',
                                  '/library/notices/${n['id']}/read',
                                  {},
                                ),
                              ),
                          ]),
                      ],
                      if (tab == 'Pengelolaan' && admin) ...[
                        Wrap(
                          children: [
                            button(
                              'Tambah buku',
                                  () => bookForm(),
                              icon: Icons.add,
                            ),
                            button(
                              'Tambah kategori',
                                  () => categoryForm(),
                              icon: Icons.category_outlined,
                            ),
                            button('Kebijakan pinjam & denda', policy),
                          ],
                        ),
                        card([
                          title('Laporan ringkas'),
                          Text(
                            'Koleksi termasuk arsip: ${report['books'] ?? 0}\nTerlambat aktif: ${report['late'] ?? 0}\nDenda final historis: ${_money(report['final_fine'])}\nPembayaran terverifikasi: ${_money(report['paid'])}',
                          ),
                          for (final s in (report['statuses'] as List? ?? []))
                            Text('${_label(s['status'])}: ${s['total']}'),
                        ]),
                        title('Kategori'),
                        for (final c in categories)
                          ListTile(
                            title: Text('${c['name']}'),
                            subtitle: Text(
                              c['active'] == true || c['active'] == 1
                                  ? 'Aktif'
                                  : 'Nonaktif',
                            ),
                            trailing: IconButton(
                              onPressed: busy ? null : () => categoryForm(c),
                              icon: const Icon(Icons.edit_outlined),
                            ),
                          ),
                        const SizedBox(height: 16),
                        title('Audit tindakan terbaru'),
                        for (final a in audits.take(50))
                          Text(
                            '${a['created_at']} UTC • akun #${a['actor_id']} • ${a['action']} #${a['subject_id']}',
                            style: const TextStyle(fontSize: 12, height: 1.8),
                          ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
