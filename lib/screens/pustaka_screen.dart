import 'dart:async';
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
  String _section = 'Koleksi';
  bool _busy = false, _enabled = false;
  String? _error, _noticeError;
  static const _navy = Color(0xFF102D50), _gold = Color(0xFFFFD34E);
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
      '${loan['title']}\nPeminjam: ${loan['borrowerName']}\nJatuh tempo ${pustakaDate(date)} (inklusif).\nDenda ${pustakaRupiah(rate)}/hari kalender setelah jatuh tempo. Tarif disalin ke pinjaman ini.',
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
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    ),
  );
  Widget _item(Map item) => _card([
    Text(
      item['title'] as String,
      style: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.bold,
        color: _navy,
      ),
    ),
    Text('${item['type']} • ${item['source']} • ${item['year'] ?? ''}'),
    if ('${item['author']}'.isNotEmpty) Text('${item['author']}'),
    Text(
      '${pustakaStatus(item['status'] as String)} • Tersedia ${item['available']}/${item['copies']} unit',
    ),
    if ('${item['reason']}'.isNotEmpty) Text('Catatan: ${item['reason']}'),
    Wrap(
      children: [
        if ('${item['url']}'.isNotEmpty)
          _button(
            'Referensi',
                () => _open(pustakaHttps(item['url'] as String)),
            icon: Icons.open_in_new,
          ),
        if (item['status'] == 'approved')
          _button('Ajukan pinjam', () async {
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
      Wrap(
        children: [
          if (_admin && loan['status'] == 'requested') ...[
            _button('Setujui', () => _approveLoan(loan)),
            _button('Tolak', () => _rejectLoan(loan)),
          ],
          if (own && loan['status'] == 'requested')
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

  @override
  Widget build(BuildContext context) {
    if (_store == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Sesi login Pustaka belum terhubung. Jalankan installer agar HomeShell menerima api dari LoginGate. Tidak ada pilihan role manual.',
          ),
        ),
      );
    }
    final unread = _rows('notices').where((n) => n['read'] != true).length;
    final items = _rows('items')
        .where(
          (i) => '${i['title']} ${i['author']} ${i['source']}'
          .toLowerCase()
          .contains(_query.text.toLowerCase()),
    )
        .toList()
        .reversed;
    return Scaffold(
      backgroundColor: const Color(0xFFF3F6FA),
      floatingActionButton: _data == null
          ? null
          : FloatingActionButton.extended(
        onPressed: _busy ? null : _addItem,
        backgroundColor: _navy,
        foregroundColor: _gold,
        icon: const Icon(Icons.add),
        label: const Text('Buku / jurnal'),
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            const Text(
              'Pustaka Kampus',
              style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.w900,
                color: _navy,
              ),
            ),
            const Text(
              'Referensi • Peminjaman • Pengembalian • Denda',
              style: TextStyle(color: _navy),
            ),
            const SizedBox(height: 8),
            const Text(
              'Lokal satu HP, bukan layanan pinjam resmi Google Scholar/SINTA atau akses jurnal berbayar. Semua akun menggunakan data pada instalasi ini.',
              style: TextStyle(fontSize: 12),
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _admin
                        ? 'Petugas: Admin'
                        : 'Akun: ${_data?['actor']['username'] ?? 'memuat…'}',
                  ),
                ),
                IconButton(
                  tooltip: 'Muat ulang',
                  onPressed: _busy ? null : _refresh,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (_busy) const LinearProgressIndicator(),
            if (_error != null)
              SelectableText(
                _error!,
                style: const TextStyle(color: Colors.red),
              ),
            if (_noticeError != null)
              Text(
                _noticeError!,
                style: const TextStyle(fontSize: 12, color: Colors.deepOrange),
              ),
            if (_data != null) ...[
              Wrap(
                spacing: 6,
                children: [
                  for (final section in [
                    'Koleksi',
                    'Pinjaman',
                    'Notifikasi',
                    if (_admin) 'Pengelolaan',
                  ])
                    ChoiceChip(
                      selected: _section == section,
                      label: Text(
                        section == 'Notifikasi'
                            ? 'Notifikasi ($unread)'
                            : section,
                      ),
                      onSelected: _busy
                          ? null
                          : (_) => setState(() => _section = section),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (_section == 'Koleksi') ...[
                _card([
                  const Text(
                    'Temukan referensi',
                    style: TextStyle(fontWeight: FontWeight.bold, color: _navy),
                  ),
                  TextField(
                    controller: _query,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Judul / topik / penulis',
                      prefixIcon: Icon(Icons.search),
                    ),
                  ),
                  Wrap(
                    children: [
                      _button(
                        'Google Scholar',
                            () => _open(pustakaScholar(_query.text)),
                        icon: Icons.travel_explore,
                      ),
                      _button(
                        'SINTA Jurnal',
                            () => _open(pustakaSinta()),
                        icon: Icons.public,
                      ),
                    ],
                  ),
                  const Text(
                    'Pencarian dibuka di browser resmi. Kembali ke aplikasi lalu masukkan judul dan tautan yang dipilih. Tidak ada scraping atau klaim hasil langsung dari Scholar/SINTA.',
                    style: TextStyle(fontSize: 12),
                  ),
                ]),
                if (items.isEmpty)
                  const Text(
                    'Belum ada koleksi cocok. Tambahkan buku/jurnal, lalu tunggu validasi Admin.',
                  ),
                for (final item in items) _item(item),
              ],
              if (_section == 'Pinjaman') ...[
                const Text(
                  'Admin melihat seluruh pinjaman; akun lain hanya pinjaman sendiri. Jatuh tempo inklusif, denda per hari kalender mulai hari berikutnya.',
                  style: TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 10),
                if (_rows('loans').isEmpty)
                  const Text('Belum ada pengajuan peminjaman.'),
                for (final loan in _rows('loans').reversed) _loan(loan),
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
                maxLength: e.key == 'paymentInfo'
                    ? 1000
                    : e.key == 'reason' || e.key == 'note'
                    ? 500
                    : e.key == 'url'
                    ? 2000
                    : 200,
                minLines:
                e.key == 'paymentInfo' ||
                    e.key == 'reason' ||
                    e.key == 'note'
                    ? 3
                    : 1,
                maxLines:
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
