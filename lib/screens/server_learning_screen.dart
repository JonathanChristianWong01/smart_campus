import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/server_account_service.dart';

String _err(Object e) => e.toString().replaceFirst('Exception: ', '');
String _time(dynamic value) {
  if (value == null) return 'Tidak ada';
  final d = DateTime.tryParse('${value.toString().replaceFirst(' ', 'T')}Z');
  return d == null ? '$value' : d.toLocal().toString().substring(0, 16);
}

Future<List<Map<String, dynamic>>> _all(
    ServerAccountService api,
    String path,
    ) async {
  final rows = <Map<String, dynamic>>[];
  for (var page = 1; page <= 100; page++) {
    final data = await api.call(
      'GET',
      '$path${path.contains('?') ? '&' : '?'}page=$page',
    );
    // Academic endpoints wrap pagination in data; learning endpoints do not.
    final paged = data['data'] is Map ? data['data'] : data;
    rows.addAll(
      (paged['data'] as List).map((e) => Map<String, dynamic>.from(e as Map)),
    );
    if (page >= (paged['last_page'] as num).toInt()) return rows;
  }
  throw Exception('Data lebih dari 100 halaman; persempit filter.');
}

class ServerLearningScreen extends StatefulWidget {
  const ServerLearningScreen({super.key, required this.api});
  final ServerAccountService api;
  @override
  State<ServerLearningScreen> createState() => _ServerLearningScreenState();
}

class _ServerLearningScreenState extends State<ServerLearningScreen> {
  bool busy = false;
  String error = '';
  List<Map<String, dynamic>> items = [], classes = [];
  bool get writer => ['admin', 'Dosen'].contains(widget.api.user?['role']);
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> run(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await work();
    } catch (e) {
      if (mounted) setState(() => error = _err(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> fetch() async {
    final result = await _all(widget.api, '/learning/items');
    if (mounted) setState(() => items = result);
  }

  Future<void> load() => run(fetch);
  Future<void> create() => run(() async {
    classes = await _all(widget.api, '/academic/classes');
    if (widget.api.user?['role'] == 'Dosen')
      classes = classes
          .where((c) => c['lecturer_id'] == widget.api.user!['id'])
          .toList();
    if (classes.isEmpty)
      throw Exception(
        'Belum ada kelas server yang dapat dikelola. Admin perlu membuat periode, mata kuliah dan kelas terlebih dahulu.',
      );
    if (!mounted) return;
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => _ItemEditor(api: widget.api, classes: classes),
      ),
    );
    if (saved == true) await fetch();
  });
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Materi & Tugas — Server'),
      actions: [
        IconButton(
          onPressed: busy ? null : load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    floatingActionButton: writer
        ? FloatingActionButton.extended(
      onPressed: busy ? null : create,
      icon: const Icon(Icons.add),
      label: const Text('Tambah'),
    )
        : null,
    body: Column(
      children: [
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'Data dari server sesuai izin kelas. Berkas hanya diunggah saat Anda memilihnya. Materi/tugas lokal lama tidak otomatis dipindahkan.',
          ),
        ),
        if (busy) const LinearProgressIndicator(),
        if (error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: SelectableText(error),
          ),
        Expanded(
          child: items.isEmpty
              ? const Center(
            child: Text('Belum ada materi/tugas yang dapat diakses.'),
          )
              : ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            itemCount: items.length,
            separatorBuilder: (_, i) => const SizedBox(height: 12),
            itemBuilder: (_, i) {
              final row = items[i];
              return Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.all(16),
                  leading: Icon(
                    row['kind'] == 'task'
                        ? Icons.assignment_outlined
                        : Icons.menu_book_outlined,
                  ),
                  title: Text('${row['title']}'),
                  subtitle: Text(
                    '${row['kind'] == 'task' ? 'Tugas' : 'Materi'} • Kelas #${row['class_id']} • ${row['status']}\nTenggat: ${_time(row['due_at'])}',
                  ),
                  isThreeLine: true,
                  onTap: busy
                      ? null
                      : () async {
                    await Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => _ItemDetail(
                          api: widget.api,
                          id: row['id'] as int,
                        ),
                      ),
                    );
                    if (mounted) load();
                  },
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _ItemEditor extends StatefulWidget {
  const _ItemEditor({required this.api, required this.classes, this.item});
  final ServerAccountService api;
  final List<Map<String, dynamic>> classes;
  final Map<String, dynamic>? item;
  @override
  State<_ItemEditor> createState() => _ItemEditorState();
}

class _ItemEditorState extends State<_ItemEditor> {
  final title = TextEditingController(), body = TextEditingController();
  int? classId;
  String kind = 'material', status = 'draft', message = '';
  DateTime? due;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    final v = widget.item;
    classId = (v?['class_id'] ?? widget.classes.first['id']) as int;
    title.text = '${v?['title'] ?? ''}';
    body.text = '${v?['body'] ?? ''}';
    kind = '${v?['kind'] ?? 'material'}';
    status = '${v?['status'] ?? 'draft'}';
    if (v?['due_at'] != null)
      due = DateTime.parse('${v!['due_at'].toString().replaceFirst(' ', 'T')}Z')
          .toLocal();
  }

  @override
  void dispose() {
    title.dispose();
    body.dispose();
    super.dispose();
  }

  String get key =>
      '${widget.api.learningScope}:item:${widget.item?['id'] ?? 'new'}';
  Map<String, dynamic> values() => {
    'class_id': classId,
    'kind': kind,
    'title': title.text,
    'body': body.text,
    'status': status,
    'due_at': kind == 'task'
        ? due?.toUtc().toIso8601String().replaceAll(
      RegExp(r'\.\d+Z$'),
      '+00:00',
    )
        : null,
  };
  Future<void> saveDraft() async {
    final p = await SharedPreferences.getInstance();
    if (!await p.setString(key, jsonEncode(values())))
      throw Exception('Draf lokal gagal disimpan.');
  }

  Future<void> restore() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(key);
      if (raw == null) throw Exception('Belum ada draf.');
      final v = jsonDecode(raw) as Map;
      if (!mounted) return;
      setState(() {
        classId = v['class_id'] as int;
        kind = v['kind'] as String;
        status = v['status'] as String;
        title.text = '${v['title']}';
        body.text = '${v['body']}';
        due = v['due_at'] == null
            ? null
            : DateTime.parse(v['due_at'] as String).toLocal();
        message = 'Draf dimuat; belum dikirim ke server.';
      });
    } catch (e) {
      if (mounted) setState(() => message = _err(e));
    }
  }

  Future<void> submit() async {
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await saveDraft();
      if (title.text.trim().isEmpty || body.text.trim().isEmpty)
        throw Exception('Judul dan isi wajib diisi. Draf tetap lokal.');
      if (kind == 'task' && due == null)
        throw Exception('Pilih tenggat tugas.');
      await widget.api.call(
        widget.item == null ? 'POST' : 'PUT',
        widget.item == null
            ? '/learning/items'
            : '/learning/items/${widget.item!['id']}',
        values(),
      );
      final p = await SharedPreferences.getInstance();
      await p.remove(key);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted)
        setState(
              () => message =
          'Belum terkonfirmasi server: ${_err(e)}. Periksa daftar sebelum mengirim ulang agar tidak membuat duplikat.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.item == null ? 'Tambah materi/tugas' : 'Edit materi/tugas',
      ),
    ),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        DropdownButtonFormField<int>(
          initialValue: classId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Kelas server'),
          items: widget.classes
              .map(
                (c) => DropdownMenuItem(
              value: c['id'] as int,
              child: Text(
                '${c['course_name']} • ${c['label']} • ${c['room']}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
              .toList(),
          onChanged: busy || widget.item != null
              ? null
              : (v) => setState(() => classId = v),
        ),
        const SizedBox(height: 20),
        DropdownButtonFormField<String>(
          initialValue: kind,
          items: const [
            DropdownMenuItem(value: 'material', child: Text('Materi')),
            DropdownMenuItem(value: 'task', child: Text('Tugas')),
          ],
          onChanged: busy || widget.item != null
              ? null
              : (v) => setState(() => kind = v!),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: title,
          enabled: !busy,
          maxLength: 180,
          decoration: const InputDecoration(
            labelText: 'Judul',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: body,
          enabled: !busy,
          minLines: 5,
          maxLines: 15,
          maxLength: 20000,
          decoration: const InputDecoration(
            labelText: 'Isi / instruksi',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 20),
        DropdownButtonFormField<String>(
          initialValue: status,
          items: [
            for (final s in ['draft', 'published', 'archived'])
              DropdownMenuItem(value: s, child: Text(s)),
          ],
          onChanged: busy ? null : (v) => setState(() => status = v!),
        ),
        if (kind == 'task')
          TextButton(
            onPressed: busy
                ? null
                : () async {
              final d = await showDatePicker(
                context: context,
                initialDate: due ?? DateTime.now(),
                firstDate: DateTime(2020),
                lastDate: DateTime(2100),
              );
              if (d == null || !context.mounted) return;
              final t = await showTimePicker(
                context: context,
                initialTime: TimeOfDay.fromDateTime(
                  due ?? DateTime.now(),
                ),
              );
              if (t != null && mounted)
                setState(
                      () => due = DateTime(
                    d.year,
                    d.month,
                    d.day,
                    t.hour,
                    t.minute,
                  ),
                );
            },
            child: Text(
              due == null
                  ? 'Pilih tenggat (zona waktu HP)'
                  : 'Tenggat lokal: $due',
            ),
          ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: busy ? null : submit,
          child: const Text('Simpan ke server'),
        ),
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: busy
              ? null
              : () async {
            try {
              await saveDraft();
              if (mounted)
                setState(
                      () => message =
                  'Draf tersimpan hanya di HP. Belum dikirim.',
                );
            } catch (e) {
              if (mounted) setState(() => message = _err(e));
            }
          },
          child: const Text('Simpan draf lokal saja'),
        ),
        TextButton(
          onPressed: busy ? null : restore,
          child: const Text('Muat draf lokal'),
        ),
        if (busy) const LinearProgressIndicator(),
        SelectableText(message),
      ],
    ),
  );
}

class _ItemDetail extends StatefulWidget {
  const _ItemDetail({required this.api, required this.id});
  final ServerAccountService api;
  final int id;
  @override
  State<_ItemDetail> createState() => _ItemDetailState();
}

class _ItemDetailState extends State<_ItemDetail> {
  Map<String, dynamic>? item;
  List<Map<String, dynamic>> files = [], submissions = [];
  String message = '';
  bool busy = false;
  final answer = TextEditingController();
  bool get student => widget.api.user?['role'] == 'Mahasiswa';
  String get key => '${widget.api.learningScope}:answer:${widget.id}';
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    answer.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await work();
    } catch (e) {
      if (mounted) setState(() => message = _err(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> fetch() async {
    final d = await widget.api.call('GET', '/learning/items/${widget.id}');
    final rows = await _all(
      widget.api,
      '/learning/items/${widget.id}/submissions',
    );
    if (mounted)
      setState(() {
        item = Map<String, dynamic>.from(d['data'] as Map);
        files = (d['files'] as List)
            .map((v) => Map<String, dynamic>.from(v as Map))
            .toList();
        submissions = rows;
      });
  }

  Future<void> load() => run(fetch);
  Future<void> upload({int? sid}) => run(() async {
    final pick = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'docx', 'pptx', 'txt', 'jpg', 'jpeg', 'png'],
    );
    if (pick == null) return;
    final path = pick.files.single.path;
    if (path == null) throw Exception('Berkas lokal tidak tersedia.');
    await widget.api.uploadLearning(widget.id, File(path), submissionId: sid);
    await fetch();
    message = 'Lampiran diterima server. Revisi lampiran jawaban menghapus penilaian lama.';
  });
  Widget fileTile(Map<String, dynamic> f) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.attach_file),
    title: Text('${f['original_name']}'),
    subtitle: Text('${f['size']} byte'),
    trailing: const Icon(Icons.download),
    onTap: busy
        ? null
        : () => run(() async {
      final file = await widget.api.downloadLearning(f);
      if (!mounted) return;
      final open = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Berkas terunduh'),
          content: const Text(
            'Checksum cocok. Buka berkas hanya jika sumbernya dipercaya. Buka dengan aplikasi lain?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Tidak'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Buka'),
            ),
          ],
        ),
      );
      if (open == true) {
        final result = await OpenFilex.open(file.path);
        message = result.message;
      } else {
        message = 'Lampiran disimpan lokal untuk akun server ini.';
      }
    }),
  );
  Future<void> inspect(Map<String, dynamic> row) => run(() async {
    final d = await widget.api.call(
      'GET',
      '/learning/submissions/${row['id']}',
    );
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _Submission(
          api: widget.api,
          data: Map<String, dynamic>.from(d['data'] as Map),
          files: (d['files'] as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList(),
        ),
      ),
    );
    await fetch();
  });
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Detail — Server'),
      actions: [
        IconButton(
          onPressed: busy ? null : load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        if (busy) const LinearProgressIndicator(),
        if (message.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: SelectableText(message),
          ),
        if (item != null) ...[
          Text(
            '${item!['title']}',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 12),
          Text('${item!['status']} • Tenggat lokal: ${_time(item!['due_at'])}'),
          const SizedBox(height: 20),
          SelectableText('${item!['body']}'),
          const SizedBox(height: 24),
          const Text(
            'Lampiran pengajar',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          for (final f in files) fileTile(f),
          if (!student) ...[
            OutlinedButton(
              onPressed: busy ? null : () => upload(),
              child: const Text('Unggah lampiran materi/tugas'),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => run(() async {
                final classes = await _all(
                  widget.api,
                  '/academic/classes',
                );
                if (!mounted) return;
                await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => _ItemEditor(
                      api: widget.api,
                      classes: classes,
                      item: item,
                    ),
                  ),
                );
                await fetch();
              }),
              child: const Text('Edit materi/tugas'),
            ),
          ],
          if (student && item!['kind'] == 'task') ...[
            const SizedBox(height: 24),
            TextField(
              controller: answer,
              enabled: !busy,
              minLines: 4,
              maxLines: 12,
              maxLength: 30000,
              decoration: const InputDecoration(
                labelText: 'Jawaban / keterangan lampiran',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: busy
                  ? null
                  : () => run(() async {
                final p = await SharedPreferences.getInstance();
                if (!await p.setString(key, answer.text))
                  throw Exception('Draf gagal disimpan.');
                if (answer.text.trim().isEmpty)
                  throw Exception('Isi jawaban dahulu.');
                await widget.api.call(
                  'POST',
                  '/learning/items/${widget.id}/submit',
                  {'answer': answer.text},
                );
                await p.remove(key);
                await fetch();
                message = 'Jawaban diterima server. Upload lampiran merupakan langkah terpisah.';
              }),
              child: const Text('Kirim / revisi jawaban ke server'),
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => run(() async {
                final p = await SharedPreferences.getInstance();
                if (!await p.setString(key, answer.text))
                  throw Exception('Draf gagal disimpan.');
                message = 'Draf jawaban hanya di HP, belum dikumpulkan.';
              }),
              child: const Text('Simpan draf lokal'),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => run(() async {
                final p = await SharedPreferences.getInstance();
                answer.text = p.getString(key) ?? '';
                message = 'Draf lokal dimuat. Tidak otomatis dikirim.';
              }),
              child: const Text('Muat draf jawaban'),
            ),
            if (submissions.isNotEmpty)
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () => upload(sid: submissions.first['id'] as int),
                child: const Text('Unggah lampiran jawaban saya'),
              ),
          ],
          const SizedBox(height: 24),
          Text(
            student ? 'Pengumpulan saya' : 'Pengumpulan kelas',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          for (final s in submissions)
            Card(
              child: ListTile(
                title: Text(
                  'Mahasiswa #${s['student_id']} • revisi ${s['revision']}',
                ),
                subtitle: Text(
                  'Dikirim: ${_time(s['submitted_at'])}\nSkor: ${s['score'] ?? 'Belum dinilai'}',
                ),
                onTap: busy ? null : () => inspect(s),
              ),
            ),
        ],
      ],
    ),
  );
}

class _Submission extends StatefulWidget {
  const _Submission({
    required this.api,
    required this.data,
    required this.files,
  });
  final ServerAccountService api;
  final Map<String, dynamic> data;
  final List<Map<String, dynamic>> files;
  @override
  State<_Submission> createState() => _SubmissionState();
}

class _SubmissionState extends State<_Submission> {
  final score = TextEditingController(), feedback = TextEditingController();
  bool busy = false;
  String message = '';
  @override
  void initState() {
    super.initState();
    score.text = '${widget.data['score'] ?? ''}';
    feedback.text = '${widget.data['feedback'] ?? ''}';
  }

  @override
  void dispose() {
    score.dispose();
    feedback.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() work) async {
    setState(() => busy = true);
    try {
      await work();
    } catch (e) {
      message = _err(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Pengumpulan — Server')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        SelectableText('${widget.data['answer']}'),
        const SizedBox(height: 20),
        Text('Skor: ${widget.data['score'] ?? 'Belum dinilai'}'),
        Text('Umpan balik: ${widget.data['feedback'] ?? '-'}'),
        for (final f in widget.files)
          ListTile(
            title: Text('${f['original_name']}'),
            trailing: const Icon(Icons.download),
            onTap: busy
                ? null
                : () => run(() async {
              final file = await widget.api.downloadLearning(f);
              if (!mounted) return;
              final open = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Berkas terunduh'),
                  content: const Text(
                    'Checksum cocok. Buka hanya jika sumber dipercaya. Lanjut ke aplikasi pembuka berkas?',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Tidak'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Buka'),
                    ),
                  ],
                ),
              );
              if (open == true) {
                final result = await OpenFilex.open(file.path);
                message = result.message;
              } else {
                message = 'Lampiran disimpan lokal untuk akun ini.';
              }
            }),
          ),
        if (widget.api.user?['role'] != 'Mahasiswa') ...[
          const SizedBox(height: 24),
          TextField(
            controller: score,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Skor tugas 0–100'),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: feedback,
            minLines: 3,
            maxLines: 8,
            maxLength: 10000,
            decoration: const InputDecoration(labelText: 'Umpan balik'),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: busy
                ? null
                : () => run(() async {
              final n = num.tryParse(score.text.replaceAll(',', '.'));
              if (n == null || !n.isFinite || n < 0 || n > 100)
                throw Exception('Skor harus 0–100.');
              await widget.api.call(
                'PATCH',
                '/learning/submissions/${widget.data['id']}/review',
                {'score': n, 'feedback': feedback.text},
              );
              message = 'Penilaian tersimpan di server. Kembali untuk memuat skor terbaru.';
            }),
            child: const Text('Simpan penilaian'),
          ),
        ],
        if (busy) const LinearProgressIndicator(),
        const SizedBox(height: 16),
        SelectableText(message),
      ],
    ),
  );
}
