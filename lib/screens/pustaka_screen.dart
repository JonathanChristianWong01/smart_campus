import '../widgets/campus_section_style.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/campus_auth_api.dart';
import '../services/pustaka_store.dart';
import '../services/pustaka_policy.dart';
import '../services/pustaka_notifications.dart';

class PustakaScreen extends StatefulWidget {
  const PustakaScreen({super.key, this.api, this.store});
  final CampusAuthApi? api;
  final PustakaStore? store;
  @override
  State<PustakaScreen> createState() => _PustakaScreenState();
}

class _PustakaScreenState extends State<PustakaScreen>
    with WidgetsBindingObserver {
  PustakaStore? _store;
  final _notifications = PustakaNotifications();
  final _query = TextEditingController();
  Timer? _timer;
  Map<String, dynamic>? _data;
  String _section = 'Katalog';
  String _category = 'Semua';
  bool _availableOnly = false;
  bool _detailOpen = false;
  bool _busy = false, _enabled = false;
  String? _error, _noticeError;
  static const _navy = Color(0xFF102D50);
  bool get _admin => _data?['actor']['role'] == 'admin';
  int get _actor => _data!['actor']['id'] as int;
  List<Map<String, dynamic>> _rows(String key) => (_data?[key] as List? ?? [])
      .map((r) => Map<String, dynamic>.from(r as Map))
      .toList();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _store =
        widget.store ?? (widget.api == null ? null : PustakaStore(widget.api!));
    _refresh();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!_busy && mounted) {
        _refresh();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy) {
      _refresh();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _query.dispose();
    super.dispose();
  }

  void _message(Object e) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'.replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _refresh() async {
    if (_busy || _store == null) {
      return;
    }
    setState(() => _busy = true);
    try {
      final data = await _store!.view();
      if (mounted) {
        setState(() {
          _data = data;
          _error = null;
        });
      }
      try {
        await _notifications.sync(await _store!.reminders());
        final enabled = await _notifications.enabled();
        if (mounted) {
          setState(() {
            _enabled = enabled;
            _noticeError = null;
          });
        }
      } catch (_) {
        if (mounted) {
          setState(
                () => _noticeError =
            'Pengingat sistem belum tersedia. Notifikasi dalam aplikasi tetap dapat dibaca.',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _data = null;
          _error = '$e';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _act(Future<void> Function() op) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      await op();
      _message('Data Pustaka tersimpan lokal.');
      if (_detailOpen && mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      _message(e);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        await _refresh();
      }
    }
  }

  Future<void> _open(Uri uri) async {
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw Exception('Tidak dapat membuka browser.');
      }
    } catch (e) {
      _message(e);
    }
  }

  Future<Map<String, String>?> _form(
      String title,
      Map<String, String> values,
      Map<String, String> labels, {
        Map<String, List<String>> choices = const {},
      }) async {
    return Navigator.of(context).push<Map<String, String>>(
      MaterialPageRoute(
        builder: (_) => _PustakaForm(
          title: title,
          values: values,
          labels: labels,
          choices: choices,
        ),
      ),
    );
  }

  Future<bool> _confirm(String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: Text(body)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Konfirmasi'),
            ),
          ],
        ),
      ) ??
          false;
  Future<DateTime?> _date({
    required DateTime first,
    required DateTime last,
    DateTime? initial,
  }) async {
    return showDatePicker(
      context: context,
      initialDate: initial ?? last,
      firstDate: DateUtils.dateOnly(first),
      lastDate: DateUtils.dateOnly(last),
    );
  }

  Future<void> _addItem() async {
    final v = await _form(
      'Ajukan buku / jurnal',
      {
        'title': _query.text.trim(),
        'type': 'Buku',
        'author': '',
        'year': '',
        'source': 'Mandiri',
        'url': '',
      },
      {
        'title': 'Judul (wajib)',
        'type': 'Jenis',
        'author': 'Penulis / penerbit',
        'year': 'Tahun terbit (opsional)',
        'source': 'Asal referensi',
        'url': 'Tautan HTTPS referensi (wajib untuk Scholar/SINTA)',
      },
      choices: {
        'type': ['Buku', 'Jurnal'],
        'source': ['Mandiri', 'Google Scholar', 'SINTA'],
      },
    );
    if (v != null && mounted) {
      await _act(
            () => _store!.addItem(
          title: v['title']!,
          type: v['type']!,
          author: v['author']!,
          year: v['year']!,
          source: v['source']!,
          url: v['url']!,
        ),
      );
    }
  }

  Future<void> _reviewItem(Map item, bool approve) async {
    final v = await _form(
      approve ? 'Validasi / atur unit' : 'Tolak koleksi',
      approve
          ? {'copies': '${item['copies'] == 0 ? 1 : item['copies']}'}
          : {'reason': ''},
      approve
          ? {'copies': 'Jumlah unit yang memang boleh dipinjam (1–999)'}
          : {'reason': 'Alasan penolakan (wajib)'},
    );
    if (v != null && mounted) {
      await _act(
            () => _store!.reviewItem(
          item['id'] as String,
          approve: approve,
          copies: int.tryParse(v['copies'] ?? '') ?? 0,
          reason: v['reason'] ?? '',
        ),
      );
    }
  }

  Future<void> _approveLoan(Map loan) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final days = _data!['settings']['days'] as int;
    final date = await _date(
      first: today,
      last: today.add(const Duration(days: 60)),
      initial: today.add(Duration(days: days)),
    );
    if (date == null || !mounted) {
      return;
    }
    final settings = _data!['settings'] as Map;
    final rate = settings['fineEnabled'] == true ? settings['rate'] as int : 0;
    if (await _confirm(
      'Setujui peminjaman?',
      '${loan['title']}\nPeminjam: ${loan['borrowerName']}\nDurasi ${date.difference(today).inDays.clamp(1, 60)} hari sejak buku benar-benar diambil. Kode pengambilan dibuat setelah persetujuan.\nDenda ${pustakaRupiah(rate)}/hari kalender setelah jatuh tempo. Tarif disalin ke pinjaman ini.',
    )) {
      if (mounted) {
        await _act(() => _store!.approveLoan(loan['id'] as String, date));
      }
    }
  }

  Future<void> _rejectLoan(Map loan) async {
    final v = await _form(
      'Tolak pengajuan pinjam',
      {'reason': ''},
      {'reason': 'Alasan (wajib)'},
    );
    if (v != null && mounted) {
      await _act(() => _store!.rejectLoan(loan['id'] as String, v['reason']!));
    }
  }

  Future<void> _return(Map loan) async {
    final first = DateTime.parse(loan['borrowedAt'] as String);
    final today = DateTime.now();
    final date = await _date(first: first, last: today);
    if (date == null || !mounted) {
      return;
    }
    final v = await _form(
      'Konfirmasi pengembalian aktual',
      {'note': ''},
      {'note': 'Catatan (wajib bila tanggal sebelum hari ini)'},
    );
    if (v == null || !mounted) {
      return;
    }
    if (await _confirm(
      'Konfirmasi barang/referensi kembali?',
      '${loan['title']}\nTanggal aktual: ${pustakaDate(date)}.\nDenda dihitung sampai tanggal ini dan dibekukan. Pengajuan kembali saja tidak menghentikan denda.',
    )) {
      if (mounted) {
        await _act(
              () => _store!.confirmReturn(loan['id'] as String, date, v['note']!),
        );
      }
    }
  }

  Future<void> _proof(Map loan) async {
    final option = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.upload_file),
              title: const Text('Pilih JPG / PNG / PDF'),
              onTap: () => Navigator.pop(c, 'file'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera),
              title: const Text('Foto bukti pembayaran'),
              onTap: () => Navigator.pop(c, 'camera'),
            ),
          ],
        ),
      ),
    );
    if (option == null) {
      return;
    }
    try {
      String? path;
      if (option == 'camera') {
        path = (await ImagePicker().pickImage(
          source: ImageSource.camera,
          imageQuality: 85,
          maxWidth: 1800,
        ))?.path;
      } else {
        final result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
          withData: false,
        );
        path = result?.files.single.path;
      }
      if (path != null && mounted) {
        final source = path;
        await _act(() => _store!.uploadProof(loan['id'] as String, source));
      }
    } catch (e) {
      _message(e);
    }
  }

  Future<void> _verify(Map payment, bool approve) async {
    String reason = '';
    if (!approve) {
      final v = await _form(
        'Tolak bukti',
        {'reason': ''},
        {'reason': 'Alasan wajib (dapat diunggah ulang)'},
      );
      if (v == null) {
        return;
      }
      reason = v['reason']!;
    } else if (!await _confirm(
      'Verifikasi pembayaran lunas?',
      'Pastikan dana ${pustakaRupiah(payment['amount'] as int)} benar-benar sudah diterima melalui kanal pembayaran Anda. Gambar bukti bukan konfirmasi bank. Ini hanya pencatatan manual, bukan transaksi otomatis.',
    )) {
      return;
    }
    if (mounted) {
      await _act(
            () => _store!.verifyPayment(payment['id'] as String, approve, reason),
      );
    }
  }

  Future<void> _openProof(Map payment) async {
    try {
      final path = await _store!.proofPath(payment['id'] as String);
      final result = await OpenFilex.open(path);
      if (result.type != ResultType.done) {
        _message('Tidak dapat membuka bukti: ${result.message}');
      }
    } catch (e) {
      _message(e);
    }
  }

  Future<void> _settings() async {
    final s = _data!['settings'] as Map;
    final v = await _form(
      'Kebijakan Pustaka (Admin)',
      {
        'days': '${s['days']}',
        'rate': '${s['rate']}',
        'enabled': s['fineEnabled'] == true ? 'Aktif' : 'Nonaktif',
        'paymentInfo': '${s['paymentInfo']}',
      },
      {
        'days': 'Durasi default (1–60 hari)',
        'rate': 'Tarif rupiah per hari (angka, tanpa titik)',
        'enabled': 'Denda keterlambatan',
        'paymentInfo':
        'Petunjuk pembayaran resmi petugas (tanpa password / rahasia)',
      },
      choices: {
        'enabled': ['Nonaktif', 'Aktif'],
      },
    );
    if (v != null && mounted) {
      await _act(
            () => _store!.settings(
          int.tryParse(v['days']!) ?? 0,
          int.tryParse(v['rate']!) ?? -1,
          v['enabled'] == 'Aktif',
          v['paymentInfo']!,
        ),
      );
    }
  }

  Widget _button(String label, VoidCallback action, {IconData? icon}) =>
      TextButton.icon(
        onPressed: _busy ? null : action,
        icon: Icon(icon ?? Icons.chevron_right, size: 18),
        label: Text(label),
      );
  Widget _card(List<Widget> children) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    ),
  );
  Widget _item(Map item, {bool detail = false}) => _card([
    if (detail) ...[_cover(item, large: true), const SizedBox(height: 16)],
    Text(
      item['title'] as String,
      style: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.bold,
        color: _navy,
      ),
    ),
    const SizedBox(height: 8),
    Text('${item['category'] ?? 'Umum'} • ${item['year'] ?? ''}'),
    if (detail) ...[
      const SizedBox(height: 12),
      Text('ISBN: ${item['isbn'] ?? '-'}'),
      Text('Penerbit: ${item['publisher'] ?? '-'}'),
      Text('Rak: ${item['shelf'] ?? '-'}'),
      const SizedBox(height: 12),
      Text(
        '${item['description'] ?? 'Belum ada deskripsi.'}',
        style: const TextStyle(height: 1.5),
      ),
      const SizedBox(height: 12),
    ],
    if ('${item['author']}'.isNotEmpty) Text('${item['author']}'),
    Text(
      '${pustakaStatus(item['status'] as String)} • Tersedia ${item['available']}/${item['copies']} unit',
    ),
    if ('${item['reason']}'.isNotEmpty) Text('Catatan: ${item['reason']}'),
    Wrap(
      children: [
        if (!detail)
          _button(
            'Detail buku',
                () => _details(item),
            icon: Icons.info_outline,
          ),
        if (_admin) _button('Edit data buku', () => _editBook(item)),
        if (_admin)
          _button('Sampul', () => _coverBook(item), icon: Icons.image_outlined),
        if ('${item['url']}'.isNotEmpty)
          _button(
            'Referensi',
                () => _open(pustakaHttps(item['url'] as String)),
            icon: Icons.open_in_new,
          ),
        if (item['status'] == 'approved' && (item['available'] as int) > 0)
          _button('Pinjam buku', () async {
            final s = _data!['settings'] as Map;
            if (await _confirm(
              'Ajukan peminjaman?',
              '${item['title']}\nAdmin akan memverifikasi ketersediaan dan menetapkan jatuh tempo. '
                  'Tarif kebijakan saat ini ${pustakaRupiah(s['fineEnabled'] == true ? s['rate'] as int : 0)}/hari. '
                  'Ketentuan akhir dicatat saat disetujui. Ini bukan hak akses jurnal berbayar.',
            )) {
              if (mounted) {
                await _act(() => _store!.requestLoan(item['id'] as String));
              }
            }
          }, icon: Icons.bookmark_add_outlined),
        if (_admin && ['pending', 'approved'].contains(item['status']))
          _button(
            item['status'] == 'pending' ? 'Validasi' : 'Atur unit',
                () => _reviewItem(item, true),
          ),
        if (_admin && item['status'] == 'pending')
          _button('Tolak', () => _reviewItem(item, false)),
        if (_admin && item['status'] == 'approved')
          _button('Arsip', () async {
            if (await _confirm(
              'Arsip koleksi?',
              'Riwayat tetap disimpan. Pengajuan/pinjaman aktif harus diselesaikan dahulu.',
            )) {
              if (mounted) {
                await _act(() => _store!.archiveItem(item['id'] as String));
              }
            }
          }),
      ],
    ),
  ]);
  Widget _loan(Map loan) {
    final own = loan['borrower'] == _actor;
    final fine = loan['fine'] as int;
    final payments = _rows(
      'payments',
    ).where((p) => p['loan'] == loan['id']).toList().reversed;
    return _card([
      Text(
        loan['title'] as String,
        style: const TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 16,
          color: _navy,
        ),
      ),
      Text(
        '${loan['id']} • ${loan['borrowerName']} • ${pustakaStatus(loan['status'] as String)}',
      ),
      const SizedBox(height: 10),
      if (['approved', 'ready'].contains(loan['status'])) ...[
        SelectableText(
          'Kode pengambilan: ${loan['pickupCode'] ?? '-'}',
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 18,
            letterSpacing: 1,
          ),
        ),
        Text(
          'Durasi ${loan['loanDays'] ?? 7} hari dimulai saat petugas menyerahkan buku.',
        ),
        const SizedBox(height: 10),
      ],
      if (loan['due'] != null &&
          ['borrowed', 'return_requested'].contains(loan['status']))
        Text(
          pustakaLateDays(loan['due'] as String, DateTime.now()) > 0
              ? 'Terlambat ${pustakaLateDays(loan['due'] as String, DateTime.now())} hari'
              : 'Sisa ${DateTime.parse(loan['due'] as String).difference(DateUtils.dateOnly(DateTime.now())).inDays} hari',
        ),
      if (loan['due'] != null)
        Text(
          'Jatuh tempo ${loan['due']} • Tarif ${pustakaRupiah(loan['fineEnabled'] == true ? loan['rate'] as int : 0)}/hari',
        ),
      if (loan['returnedAt'] != null)
        Text('Kembali aktual ${loan['returnedAt']}'),
      if ('${loan['reason']}'.isNotEmpty) Text('Catatan: ${loan['reason']}'),
      Text(
        '${loan['status'] == 'returned' ? 'Denda final' : 'Denda sementara'}: ${pustakaRupiah(fine)}${loan['paid'] == true ? ' • LUNAS' : ''}',
        style: TextStyle(
          color: fine > 0 && loan['paid'] != true ? Colors.red.shade800 : _navy,
          fontWeight: FontWeight.bold,
        ),
      ),
      if (loan['status'] == 'return_requested')
        const Text(
          'Denda masih berjalan sampai tanggal pengembalian aktual dikonfirmasi Admin.',
          style: TextStyle(fontSize: 12),
        ),
      if (loan['extensionStatus'] != null)
        Text(
          'Perpanjangan: ${pustakaStatus(loan['extensionStatus'] as String)} • ${loan['extensionReason'] ?? ''}',
        ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (own &&
              loan['status'] == 'borrowed' &&
              loan['extensionStatus'] != 'pending')
            _button(
              'Ajukan perpanjangan',
                  () => _act(() => _store!.requestExtension(loan['id'] as String)),
            ),
          if (_admin &&
              loan['status'] == 'borrowed' &&
              loan['extensionStatus'] == 'pending') ...[
            _button('Setujui perpanjangan', () => _extension(loan, true)),
            _button('Tolak perpanjangan', () => _extension(loan, false)),
          ],
          if (_admin && loan['status'] == 'requested') ...[
            _button('Setujui', () => _approveLoan(loan)),
            _button('Tolak', () => _rejectLoan(loan)),
          ],
          if (_admin && loan['status'] == 'approved')
            _button(
              'Tandai siap diambil',
                  () => _act(() => _store!.readyLoan(loan['id'] as String)),
            ),
          if (_admin && loan['status'] == 'ready')
            _button('Konfirmasi pengambilan', () => _collect(loan)),
          if (_admin && ['approved', 'ready'].contains(loan['status']))
            _button('Lepas reservasi', () => _release(loan)),
          if (own &&
              ['requested', 'approved', 'ready'].contains(loan['status']))
            _button(
              'Batalkan',
                  () => _act(() => _store!.cancelLoan(loan['id'] as String)),
            ),
          if (own && loan['status'] == 'borrowed')
            _button('Selesai / kembalikan', () async {
              if (await _confirm(
                'Ajukan pengembalian?',
                'Serahkan barang/selesaikan hak pakai sesuai petugas. Admin tetap harus mengonfirmasi tanggal pengembalian aktual.',
              )) {
                if (mounted) {
                  await _act(() => _store!.requestReturn(loan['id'] as String));
                }
              }
            }),
          if (_admin &&
              ['borrowed', 'return_requested'].contains(loan['status']))
            _button('Konfirmasi kembali', () => _return(loan)),
        ],
      ),
      if (loan['status'] == 'returned' && fine > 0 && loan['paid'] != true) ...[
        const Divider(),
        Text('Petunjuk pembayaran:\n${_data!['settings']['paymentInfo']}'),
        const Text(
          'Tidak ada penarikan saldo atau pembayaran otomatis. Bayar hanya melalui kanal resmi yang diverifikasi petugas.',
          style: TextStyle(fontSize: 12),
        ),
        if (own)
          _button('Unggah bukti', () => _proof(loan), icon: Icons.receipt_long),
      ],
      for (final p in payments) ...[
        const Divider(),
        Text(
          'Bukti ${p['id']} • ${pustakaRupiah(p['amount'] as int)} • ${pustakaStatus(p['status'] as String)}',
        ),
        if ('${p['reason']}'.isNotEmpty) Text('Catatan: ${p['reason']}'),
        Wrap(
          children: [
            _button('Lihat bukti', () => _openProof(p)),
            if (_admin && p['status'] == 'pending') ...[
              _button('Verifikasi lunas', () => _verify(p, true)),
              _button('Tolak bukti', () => _verify(p, false)),
            ],
          ],
        ),
      ],
    ]);
  }

  Widget _cover(Map item, {bool large = false}) {
    final path = item['cover'];
    final size = large ? 180.0 : 72.0;
    Widget fallback() => Container(
      width: large ? double.infinity : size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xffe8eef6),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(
        Icons.menu_book_outlined,
        size: large ? 64 : 32,
        color: _navy,
      ),
    );
    if (path is! String || path.isEmpty) return fallback();
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Image.file(
        File(path),
        width: large ? double.infinity : size,
        height: size,
        fit: BoxFit.contain,
        cacheWidth: large ? 640 : 200,
        errorBuilder: (_, e, st) => fallback(),
      ),
    );
  }

  Future<void> _details(Map item) async {
    _detailOpen = true;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Detail buku')),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [_item(item, detail: true)],
            ),
          ),
        ),
      ),
    );
    _detailOpen = false;
    if (mounted) await _refresh();
  }

  Future<void> _editBook([Map? book]) async {
    final input = <String, String>{
      for (final k in [
        'title',
        'author',
        'year',
        'isbn',
        'category',
        'publisher',
        'shelf',
        'description',
      ])
        k: '${book?[k] ?? (k == 'category' ? 'Umum' : '')}',
      'copies': '${book?['copies'] ?? 1}',
    };
    final v = await _form(
      book == null ? 'Tambah buku perpustakaan' : 'Edit data buku',
      input,
      {
        'title': 'Judul buku',
        'author': 'Penulis',
        'isbn': 'ISBN (opsional, 10/13 karakter)',
        'category': 'Kategori',
        'publisher': 'Penerbit',
        'year': 'Tahun terbit',
        'shelf': 'Lokasi rak',
        'description': 'Deskripsi / ringkasan',
        'copies': 'Total eksemplar (termasuk yang dipinjam)',
      },
    );
    if (v != null && mounted)
      await _act(
            () => _store!.saveBook(
          id: book?['id'] as String?,
          input: v,
          copies: int.tryParse(v['copies'] ?? '') ?? -1,
        ),
      );
  }

  Future<void> _coverBook(Map book) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png'],
    );
    final path = picked?.files.single.path;
    if (path != null && mounted)
      await _act(() => _store!.setCover(book['id'] as String, path));
  }

  Future<void> _collect(Map loan) async {
    final values = await _form(
      'Verifikasi kode pengambilan',
      {'code': ''},
      {'code': 'Kode yang ditunjukkan peminjam'},
    );
    if (values != null && mounted)
      await _act(
            () => _store!.collectLoan(loan['id'] as String, values['code'] ?? ''),
      );
  }

  Future<void> _release(Map loan) async {
    final v = await _form(
      'Lepas reservasi',
      {'reason': ''},
      {'reason': 'Alasan pembatalan'},
    );
    if (v != null && mounted)
      await _act(
            () =>
            _store!.releaseReservation(loan['id'] as String, v['reason'] ?? ''),
      );
  }

  Future<void> _extension(Map loan, bool approve) async {
    if (approve) {
      final old = DateTime.parse(loan['due'] as String);
      final next = await _date(
        first: old.add(const Duration(days: 1)),
        last: old.add(const Duration(days: 30)),
        initial: old.add(const Duration(days: 7)),
      );
      if (next != null && mounted)
        await _act(
              () => _store!.reviewExtension(loan['id'] as String, true, due: next),
        );
    } else {
      final v = await _form(
        'Tolak perpanjangan',
        {'reason': ''},
        {'reason': 'Alasan penolakan'},
      );
      if (v != null && mounted)
        await _act(
              () => _store!.reviewExtension(
            loan['id'] as String,
            false,
            reason: v['reason'] ?? '',
          ),
        );
    }
  }

  Widget _bookTile(Map item) => Card(
    margin: const EdgeInsets.only(bottom: 14),
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: _busy ? null : () => _details(item),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _cover(item),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${item['title']}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text('${item['category'] ?? 'Umum'} • ${item['year'] ?? ''}'),
                  const SizedBox(height: 8),
                  Text(
                    item['status'] == 'approved'
                        ? ((item['available'] as int) > 0
                        ? 'Tersedia ${item['available']} eksemplar'
                        : 'Stok habis / sedang dipinjam atau direservasi')
                        : pustakaStatus(item['status'] as String),
                    style: TextStyle(
                      color: (item['available'] as int) > 0
                          ? const Color(0xff22724e)
                          : _navy,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: _navy),
          ],
        ),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) =>
      Theme(data: campusSectionTheme(context), child: _buildPage(context));

  Widget _buildPage(BuildContext context) {
    if (_store == null)
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Pustaka lokal memerlukan sesi akun lokal. Mode server tidak dicampur dengan akun lokal.',
          ),
        ),
      );
    final unread = _rows('notices').where((n) => n['read'] != true).length;
    final all = _rows('items');
    final categories =
    all.map((i) => '${i['category'] ?? 'Umum'}').toSet().toList()..sort();
    final items = all.where((i) {
      final searchable =
      '${i['title']} ${i['author']} ${i['category'] ?? 'Umum'} ${i['isbn'] ?? ''}'
          .toLowerCase();
      return searchable.contains(_query.text.toLowerCase().trim()) &&
          (_category == 'Semua' || (i['category'] ?? 'Umum') == _category) &&
          (!_availableOnly ||
              (i['status'] == 'approved' && (i['available'] as int) > 0));
    }).toList();
    final featured = all.where((i) => i['status'] == 'approved').toList()
      ..sort(
            (a, b) => (b['loanCount'] as int? ?? 0).compareTo(
          a['loanCount'] as int? ?? 0,
        ),
      );
    final active = _rows('loans')
        .where(
          (l) => [
        'requested',
        'approved',
        'ready',
        'borrowed',
        'return_requested',
      ].contains(l['status']),
    )
        .toList()
        .reversed;
    final history = _rows('loans')
        .where(
          (l) => ['returned', 'cancelled', 'rejected'].contains(l['status']),
    )
        .toList()
        .reversed;
    return Scaffold(
      backgroundColor: const Color(0xfff5f6f8),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
            children: [
              CampusSectionTitle(
                'Pustaka',
                subtitle: 'Katalog dan peminjaman buku kampus.',
                action: IconButton(
                  tooltip: 'Muat ulang',
                  onPressed: _busy ? null : _refresh,
                  icon: const Icon(Icons.refresh, size: 22, color: _navy),
                ),
              ),
              Row(
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xffe9eef5),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      child: Text(
                        'Lokal',
                        style: TextStyle(
                          fontSize: 12,
                          color: _navy,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      _admin
                          ? 'Admin'
                          : '${_data?['actor']['username'] ?? 'Memuat…'}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xff637083),
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Penyimpanan pustaka'),
                        content: const Text(
                          'Data pustaka ini tersimpan pada HP, bukan sinkron MySQL. Akun lokal dan akun server tetap terpisah.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Tutup'),
                          ),
                        ],
                      ),
                    ),
                    icon: const Icon(Icons.info_outline, size: 16),
                    label: const Text('Info', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_busy) const LinearProgressIndicator(),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: SelectableText(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (_noticeError != null)
                Text(
                  _noticeError!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Colors.deepOrange,
                  ),
                ),
              if (_data != null) ...[
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final section in [
                        'Katalog',
                        'Pinjaman',
                        'Riwayat',
                        'Notifikasi',
                        if (_admin) 'Pengelolaan',
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 7),
                          child: ChoiceChip(
                            selected: _section == section,
                            label: Text(
                              section == 'Pinjaman'
                                  ? (_admin ? 'Transaksi' : 'Pinjaman Saya')
                                  : section == 'Notifikasi'
                                  ? unread == 0
                                  ? 'Notifikasi'
                                  : 'Notifikasi ($unread)'
                                  : section,
                            ),
                            onSelected: _busy
                                ? null
                                : (_) => setState(() => _section = section),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                if (_section == 'Katalog') ...[
                  TextField(
                    controller: _query,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Cari judul atau penulis',
                      prefixIcon: const Icon(Icons.search),
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final category in ['Semua', ...categories])
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: FilterChip(
                              label: Text(category),
                              selected: _category == category,
                              onSelected: (_) =>
                                  setState(() => _category = category),
                            ),
                          ),
                      ],
                    ),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Tersedia saja',
                      style: TextStyle(fontSize: 14),
                    ),
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    value: _availableOnly,
                    onChanged: (v) =>
                        setState(() => _availableOnly = v ?? false),
                    controlAffinity: ListTileControlAffinity.leading,
                  ),
                  if (featured.isNotEmpty &&
                      _query.text.trim().isEmpty &&
                      _category == 'Semua' &&
                      !_availableOnly) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Pilihan koleksi',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (final book in featured.take(2)) _bookTile(book),
                  ],
                  const SizedBox(height: 12),
                  Text(
                    'Seluruh koleksi (${items.length})',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (items.isEmpty)
                    _card([
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Column(
                            children: [
                              const Icon(
                                Icons.menu_book_outlined,
                                size: 32,
                                color: Color(0xff718096),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                all.isEmpty
                                    ? 'Katalog masih kosong'
                                    : 'Buku tidak ditemukan',
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 7),
                              Text(
                                all.isEmpty
                                    ? 'Koleksi yang ditambahkan akan tampil di sini.'
                                    : 'Coba kata kunci atau filter lain.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: Color(0xff637083),
                                  height: 1.5,
                                ),
                              ),
                              if (_admin && all.isEmpty) ...[
                                const SizedBox(height: 12),
                                TextButton(
                                  onPressed: _busy
                                      ? null
                                      : () => setState(
                                        () => _section = 'Pengelolaan',
                                  ),
                                  child: const Text('Kelola katalog'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ]),
                  for (final item in items) _bookTile(item),
                  const SizedBox(height: 16),
                  _card([
                    Text(
                      _admin
                          ? 'Ringkasan transaksi lokal'
                          : 'Ringkasan pinjaman saya',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${active.length} pengajuan/reservasi/pinjaman aktif • ${history.length} riwayat selesai',
                    ),
                  ]),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Referensi ilmiah & usulan koleksi'),
                    children: [
                      const Text(
                        'Scholar/SINTA dibuka di browser resmi; bukan sumber stok perpustakaan.',
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _button(
                            'Google Scholar',
                                () => _open(pustakaScholar(_query.text)),
                          ),
                          _button('SINTA', () => _open(pustakaSinta())),
                          _button('Usulkan buku/jurnal', _addItem),
                        ],
                      ),
                    ],
                  ),
                ],
                if (_section == 'Pinjaman') ...[
                  const Text(
                    'Persetujuan mencadangkan stok. Buku mulai dipinjam dan tenggat dimulai setelah petugas memverifikasi kode pengambilan.',
                    style: TextStyle(height: 1.5),
                  ),
                  const SizedBox(height: 16),
                  if (active.isEmpty)
                    _card([const Text('Tidak ada pinjaman aktif.')]),
                  for (final loan in active) _loan(loan),
                ],
                if (_section == 'Riwayat') ...[
                  if (history.isEmpty) const Text('Belum ada riwayat.'),
                  for (final loan in history) _loan(loan),
                ],
                if (_section == 'Notifikasi') ...[
                  _card([
                    Text(
                      'Pengingat HP: ${_enabled ? 'aktif' : 'nonaktif / izin belum diberikan'}',
                    ),
                    const Text(
                      'Notifikasi layar kunci bersifat umum, tanpa nama/judul/denda. Ini satu HP bersama, bukan push ke HP akun lain. Android dapat menunda pengingat.',
                      style: TextStyle(fontSize: 12),
                    ),
                    Wrap(
                      children: [
                        _button(
                          'Aktifkan / minta izin',
                              () async {
                            try {
                              final ok = await _notifications.request();
                              if (mounted) {
                                setState(() => _enabled = ok);
                                _message(
                                  ok
                                      ? 'Pengingat diaktifkan.'
                                      : 'Izin tidak diberikan atau diblokir. Periksa pengaturan notifikasi Android.',
                                );
                                await _refresh();
                              }
                            } catch (e) {
                              _message(e);
                            }
                          },
                          icon: Icons.notifications_active_outlined,
                        ),
                        _button('Nonaktifkan', () async {
                          try {
                            await _notifications.disable();
                            if (mounted) {
                              setState(() => _enabled = false);
                            }
                          } catch (e) {
                            _message(e);
                          }
                        }),
                        _button(
                          'Tandai dibaca',
                              () => _act(() => _store!.markRead()),
                        ),
                      ],
                    ),
                  ]),
                  if (_rows('notices').isEmpty)
                    const Text('Belum ada notifikasi untuk akun ini.'),
                  for (final n in _rows('notices').reversed)
                    _card([
                      Text(
                        n['body'] as String,
                        style: TextStyle(
                          fontWeight: n['read'] == true
                              ? FontWeight.normal
                              : FontWeight.bold,
                        ),
                      ),
                      Text('${n['at']}', style: const TextStyle(fontSize: 11)),
                    ]),
                ],

                if (_section == 'Pengelolaan' && _admin) ...[
                  FilledButton.icon(
                    onPressed: _busy ? null : () => _editBook(),
                    icon: const Icon(Icons.add),
                    label: const Text('Tambah buku katalog'),
                  ),
                  const SizedBox(height: 16),
                  _card([
                    const Text(
                      'Ringkasan laporan lokal',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Koleksi: ${all.length} • Aktif: ${active.length} • Riwayat: ${history.length}',
                    ),
                    Text(
                      'Terlambat: ${_rows('loans').where((l) => ['borrowed', 'return_requested'].contains(l['status']) && l['due'] != null && pustakaLateDays(l['due'] as String, DateTime.now()) > 0).length}',
                    ),
                    const Text(
                      'Denda berjalan adalah estimasi, bukan saldo pembayaran otomatis.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  for (final item in all) _item(item),
                ],
                if (_section == 'Pengelolaan' && _admin) ...[
                  _card([
                    Text('Durasi default: ${_data!['settings']['days']} hari'),
                    Text(
                      'Denda: ${_data!['settings']['fineEnabled'] == true ? 'aktif' : 'nonaktif'} • ${pustakaRupiah(_data!['settings']['rate'] as int)}/hari',
                    ),
                    const Text(
                      'Awal instalasi: denda nonaktif. Tarif disalin saat pinjaman disetujui; perubahan tidak menghitung ulang pinjaman lama.',
                      style: TextStyle(fontSize: 12),
                    ),
                    _button(
                      'Atur kebijakan & pembayaran',
                      _settings,
                      icon: Icons.settings,
                    ),
                  ]),
                  const Text(
                    'Audit tindakan terakhir (lokal, bukan audit antimanipulasi)',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (final a in _rows('audit'))
                    ListTile(
                      dense: true,
                      title: Text('${a['action']} • ${a['ref']}'),
                      subtitle: Text('Akun #${a['actor']} • ${a['at']}'),
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PustakaForm extends StatefulWidget {
  const _PustakaForm({
    required this.title,
    required this.values,
    required this.labels,
    required this.choices,
  });
  final String title;
  final Map<String, String> values, labels;
  final Map<String, List<String>> choices;
  @override
  State<_PustakaForm> createState() => _PustakaFormState();
}

class _PustakaFormState extends State<_PustakaForm> {
  late final Map<String, TextEditingController> _controllers;
  @override
  void initState() {
    super.initState();
    _controllers = {
      for (final e in widget.values.entries)
        e.key: TextEditingController(text: e.value),
    };
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final e in widget.labels.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: widget.choices.containsKey(e.key)
                  ? DropdownButtonFormField<String>(
                initialValue: _controllers[e.key]!.text,
                decoration: InputDecoration(
                  labelText: e.value,
                  border: const OutlineInputBorder(),
                ),
                items: widget.choices[e.key]!
                    .map(
                      (v) => DropdownMenuItem(value: v, child: Text(v)),
                )
                    .toList(),
                onChanged: (v) {
                  if (v != null) {
                    _controllers[e.key]!.text = v;
                  }
                },
              )
                  : TextField(
                controller: _controllers[e.key],
                maxLength: e.key == 'description'
                    ? 3000
                    : e.key == 'paymentInfo'
                    ? 1000
                    : e.key == 'reason' || e.key == 'note'
                    ? 500
                    : e.key == 'url'
                    ? 2000
                    : 200,
                minLines:
                e.key == 'description' ||
                    e.key == 'paymentInfo' ||
                    e.key == 'reason' ||
                    e.key == 'note'
                    ? 3
                    : 1,
                maxLines:
                e.key == 'description' ||
                    e.key == 'paymentInfo' ||
                    e.key == 'reason' ||
                    e.key == 'note'
                    ? 5
                    : 1,
                keyboardType:
                ['copies', 'days', 'rate', 'year'].contains(e.key)
                    ? TextInputType.number
                    : e.key == 'url'
                    ? TextInputType.url
                    : TextInputType.text,
                decoration: InputDecoration(
                  labelText: e.value,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
          const Text(
            'Data disimpan di HP ini. Validasi hak akses dan isian dilakukan saat disimpan.',
            style: TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => Navigator.pop(context, {
              for (final e in _controllers.entries) e.key: e.value.text,
            }),
            child: const Text('Simpan / lanjutkan'),
          ),
        ],
      ),
    ),
  );
}
