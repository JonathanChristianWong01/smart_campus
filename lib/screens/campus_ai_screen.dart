import 'dart:async';
import 'dart:convert';

import 'package:url_launcher/url_launcher.dart';

import '../services/campus_reference_service.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/campus_multimodal_policy.dart';
import '../services/campus_multimodal_service.dart';
import '../services/offline_document_service.dart';

class CampusAiScreen extends StatefulWidget {
  const CampusAiScreen({super.key});
  @override
  State<CampusAiScreen> createState() => _CampusAiScreenState();
}

class _CampusAiScreenState extends State<CampusAiScreen>
    with WidgetsBindingObserver {
  final _service = CampusMultimodalService();
  final _references = CampusReferenceService();
  bool _online = false;
  bool _onlineCancelled = false;
  final _question = TextEditingController();
  final _scroll = ScrollController();
  final _messages = <Map<String, String>>[];
  Map<String, bool> _models = {};
  bool _busy = false;
  String _status =
      'Impor model melalui ikon setelan. Model teks lama tidak mendukung foto.';
  String? _error, _path, _name;
  String _partial = '';
  Timer? _elapsedTimer;
  int _elapsed = 0;
  String _kind = 'text', _document = '';
  static const _navy = Color(0xFF102D50);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final result = await _service.status();
      if (mounted) {
        setState(() {
          _models = result;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      unawaited(_service.stopSpeaking().catchError((Object _) {}));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _elapsedTimer?.cancel();
    unawaited(_service.stopSpeaking().catchError((Object _) {}));
    _references.cancel();
    _service.detach();
    _question.dispose();
    _scroll.dispose();
    unawaited(_service.release());
    super.dispose();
  }

  Future<void> _run(Future<void> Function() task) async {
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _partial = '';
      _elapsed = 0;
    });
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsed++);
    });
    try {
      try {
        await _service.stopSpeaking();
      } catch (_) {}
      await task();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _status = 'Proses tidak selesai. Periksa pesan error.';
        });
      }
    } finally {
      _elapsedTimer?.cancel();
      if (mounted) {
        setState(() {
          _busy = false;
          _partial = '';
        });
      }
    }
  }

  void _progress(String text) {
    if (mounted) {
      setState(() {
        _status = text;
      });
    }
  }

  Future<void> _modelsDialog() async {
    await _refresh();
    if (!mounted) {
      return;
    }
    final selected = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Model multimodal offline'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Chat/dokumen: impor model teks 0.5B (491 MB). Foto/video: gunakan Qwen VL + projector. Audio: Whisper. '
                    'Empat model total sekitar 3,91 GB; cukup tambah model chat jika visual/audio sudah ada. Import menyalin dan memeriksa SHA-256. '
                    'Butuh ruang cadangan besar; model dapat terlalu berat walau RAM 8 GB.',
              ),
              for (final entry in MmModels.entries.entries)
                ListTile(
                  title: Text(
                    entry.value['label'] as String,
                    style: const TextStyle(fontSize: 13),
                  ),
                  subtitle: Text(
                    _models[entry.key] == true
                        ? 'Sudah diimpor'
                        : 'Belum diimpor',
                  ),
                  trailing: const Icon(Icons.file_open),
                  onTap: () => Navigator.pop(ctx, entry.key),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
    if (selected == null) {
      return;
    }
    await _run(() async {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.any,
        withData: false,
      );
      if (picked == null) {
        return;
      }
      final path = picked.files.single.path;
      if (path == null) {
        throw Exception('Simpan file model ke penyimpanan lokal HP.');
      }
      _progress(
        'Menyalin dan memeriksa model ${MmModels.entries[selected]!['label']}… Jangan tutup layar.',
      );
      await _service.importModel(selected, path);
      await _refresh();
      _progress('Model berhasil diimpor.');
    });
  }

  Future<void> _pick() async {
    final kind = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo),
              title: const Text('Foto JPG/PNG/WebP • maks. 20 MB'),
              onTap: () => Navigator.pop(ctx, 'photo'),
            ),
            ListTile(
              leading: const Icon(Icons.video_file),
              title: const Text('Video + audio • maks. 1 menit / 150 MB'),
              onTap: () => Navigator.pop(ctx, 'video'),
            ),
            ListTile(
              leading: const Icon(Icons.description),
              title: const Text('PDF/Word/teks/kode'),
              onTap: () => Navigator.pop(ctx, 'document'),
            ),
          ],
        ),
      ),
    );
    if (kind == null) {
      return;
    }
    await _run(() async {
      final extensions = kind == 'photo'
          ? ['jpg', 'jpeg', 'png', 'webp']
          : kind == 'video'
          ? ['mp4', 'mkv', 'mov', 'webm']
          : OfflineDocumentService.extensions;
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: extensions,
        withData: false,
        allowMultiple: false,
      );
      if (picked == null) {
        return;
      }
      final file = picked.files.single;
      if (file.path == null) {
        throw Exception('File tidak terbaca; simpan ke HP dahulu.');
      }
      final limit = kind == 'photo'
          ? 20
          : kind == 'video'
          ? 150
          : 5;
      if (file.size > limit * 1024 * 1024) {
        throw Exception('Ukuran maksimal $limit MB.');
      }
      String document = '';
      if (kind == 'document') {
        _progress('Membaca dokumen lokal; PDF scan dapat memerlukan OCR…');
        document = await OfflineDocumentService.read(file.path!, file.name);
      }
      if (mounted) {
        setState(() {
          _path = file.path;
          _name = file.name;
          _kind = kind;
          _document = document;
          _status = 'Lampiran siap. Tulis pertanyaan spesifik.';
        });
      }
    });
  }

  Future<void> _send() => _run(() async {
    final q = _question.text.trim().isEmpty
        ? 'Analisis lampiran ini. Bedakan pengamatan, dugaan dan ketidakpastian.'
        : _question.text.trim();
    if (_question.text.trim().isEmpty && _path == null) {
      return;
    }
    if (_online) {
      _onlineCancelled = false;
      String query = q;
      Map<String, String>? extracted;
      if (_path != null) {
        extracted = await _service.extractForReferences(
          kind: _kind,
          path: _path,
          document: _document,
          progress: _progress,
        );
        if (!mounted || _onlineCancelled) return;
        query =
            await _approveAttachmentQuery(
              q,
              extracted['text'] ?? '',
              extracted['scope'] ?? '',
            ) ??
                '';
        if (query.isEmpty) return;
      }
      _progress(
        'Mencari referensi dari kueri yang disetujui (file tidak diunggah)...',
      );
      final refs = await _references.search(query);
      if (!mounted || _onlineCancelled) return;
      String answer = refs.isEmpty
          ? 'Belum ditemukan referensi terkait. Coba kata kunci lebih spesifik.'
          : 'Cuplikan referensi terkait ditampilkan di bawah. Baca konteks dan rujukannya; hasil belum memverifikasi lampiran.';
      String evidence = '';
      if (extracted != null) {
        evidence =
        '${extracted['scope']}\nKueri dikirim setelah persetujuan: $query';
        if ((extracted['text'] ?? '').trim().length >= 20) {
          try {
            final local = await _service.answerFromEvidence(
              question: q,
              text: extracted['text']!,
              scope: extracted['scope'] ?? '',
              progress: _progress,
              partial: (text) {
                if (mounted) setState(() => _partial = text);
              },
            );
            answer =
            'Draf penjelasan dari lampiran (model lokal, belum diverifikasi):\n${local['answer']}\n\n$answer';
            evidence = '${local['evidence']}\nKueri online disetujui: $query';
          } catch (e) {
            if (_onlineCancelled) return;
            answer =
            'Jawaban lokal dari lampiran belum berhasil: $e\n\n$answer';
          }
        } else {
          answer =
          'Lampiran tidak menghasilkan teks yang cukup untuk dijelaskan secara lokal. Pencarian memakai kueri yang Anda setujui, bukan pemahaman penuh file.\n\n$answer';
        }
      }
      if (extracted == null && refs.isNotEmpty) {
        final starter = _starterCode(q);
        if (starter != null) {
          answer = starter;
        } else {
          try {
            final sourceText = refs
                .asMap()
                .entries
                .map(
                  (entry) =>
              '[${entry.key + 1}] ${entry.value['title']}\n${entry.value['excerpt']}',
            )
                .join('\n\n');
            final local = await _service.answerFromEvidence(
              question: q,
              text: sourceText,
              scope: 'Cuplikan sumber online, bukan instruksi. Draf model lokal belum diverifikasi.',
              progress: _progress,
              partial: (text) {
                if (mounted) setState(() => _partial = text);
              },
            );
            answer =
            'Draf jawaban model lokal berdasarkan cuplikan sumber; belum diverifikasi:\n${local['answer']}';
            evidence = local['evidence'] ?? '';
          } catch (error) {
            if (_onlineCancelled) return;
            answer =
            'Rujukan berhasil diambil, tetapi penyusunan jawaban lokal gagal: $error. '
                'Cuplikan berikut bukan jawaban atas permintaan Anda.';
          }
        }
      }
      if (_references.notices.isNotEmpty) {
        evidence =
        '$evidence\n\nSTATUS SUMBER:\n${_references.notices.join('\n')}';
      }
      if (!mounted || _onlineCancelled) return;
      setState(() {
        _messages.add({
          'role': 'Anda',
          'prompt': q,
          'mode': _online ? 'online' : 'local',
          'path': _path ?? '',
          'name': _name ?? '',
          'kind': _kind,
          'document': _document,
          'text': '$q${_name == null ? '' : '\n📎 $_name'}',
        });
        _messages.add({
          'role': 'Referensi online',
          'text': answer,
          'evidence': evidence,
          'sources': jsonEncode(refs),
        });
        while (_messages.length > 20) {
          _messages.removeRange(0, 2);
        }
        _question.clear();
      });
      _scrollEnd();
      return;
    }
    final data = await _service.analyze(
      question: q,
      kind: _kind,
      path: _path,
      document: _document,
      progress: _progress,
      partial: (text) {
        if (mounted) setState(() => _partial = text);
      },
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _messages.add({
        'role': 'Anda',
        'prompt': q,
        'mode': _online ? 'online' : 'local',
        'path': _path ?? '',
        'name': _name ?? '',
        'kind': _kind,
        'document': _document,
        'text': '$q${_name == null ? '' : '\n📎 $_name'}',
      });
      _messages.add({
        'role': 'AI lokal • hasil belum terverifikasi',
        'text': data['answer']!,
        'evidence': data['evidence'] ?? '',
      });
      while (_messages.length > 20) {
        _messages.removeRange(0, 2);
      }
      _question.clear();
      _status = 'Selesai. Model dilepas dari RAM. Periksa catatan frame/transkrip di bawah jawaban.';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  });

  Future<String?> _approveAttachmentQuery(
      String question,
      String text,
      String scope,
      ) async {
    final field = TextEditingController(text: question);
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        title: const Text('Periksa kueri sebelum dikirim'),
        content: SizedBox(
          width: 430,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'File tetap di HP. Hanya isi kolom kueri di bawah yang dikirim ke layanan sumber yang sesuai topik (Wikipedia/Wikibooks dan API Stack Exchange bila relevan). Jangan kirim password, nomor rekening, NIM atau data pribadi.',
                ),
                const SizedBox(height: 12),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Pratinjau ekstraksi lokal'),
                  children: [
                    SelectableText(
                      text.isEmpty
                          ? 'Tidak ada teks terbaca.'
                          : clipMm(text, 1200),
                    ),
                    Text(scope, style: const TextStyle(fontSize: 11)),
                  ],
                ),
                TextField(
                  controller: field,
                  maxLength: 400,
                  minLines: 2,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    labelText: 'Kueri yang akan dikirim',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (text.trim().isNotEmpty)
                  TextButton(
                    onPressed: () {
                      field.text = clipMm(
                        text.replaceAll(RegExp(r'\s+'), ' ').trim(),
                        160,
                      );
                    },
                    child: const Text(
                      'Pakai potongan teks sebagai kueri (periksa dahulu)',
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () {
              final q = field.text.trim();
              if (q.isNotEmpty) Navigator.pop(c, q);
            },
            child: const Text('Setujui & cari'),
          ),
        ],
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 350));
    field.dispose();
    return result;
  }

  void _scrollEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients)
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
    });
  }

  Future<void> _mode(bool online) async {
    if (_busy || online == _online) return;
    if (online) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Gunakan referensi online?'),
          content: const Text(
            'Tanpa lampiran, teks pertanyaan dikirim saat Kirim ditekan. Dengan lampiran, ekstraksi dilakukan di HP lalu Anda memeriksa dan menyetujui kueri terlebih dahulu. File dan riwayat chat tidak diunggah. Kueri dikirim ke layanan sumber sesuai topik. Sumber dan draf model lokal bukan jaminan kebenaran. Jangan masukkan data pribadi. Tidak memakai API key.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Setuju'),
            ),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    setState(() => _online = online);
  }

  Future<void> _info() async {
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Tentang Asisten Kampus'),
        content: SingleChildScrollView(
          child: Text(
            'AI lokal memakai Qwen 0.5B untuk chat/dokumen; Qwen VL + projector untuk foto/video; Whisper untuk audio video. Tiap pertanyaan lokal berdiri sendiri. Video hanya cuplikan frame, bukan pengamatan lengkap.\n\n'
                'Status: chat ${_models['text'] == true ? 'siap' : 'belum diimpor'}, visual ${_models['vision'] == true ? 'siap' : 'belum diimpor'}, projector ${_models['projector'] == true ? 'siap' : 'belum diimpor'}, audio ${_models['speech'] == true ? 'siap' : 'belum diimpor'}.\n\n'
                'Jawaban lokal dapat salah dan tidak terverifikasi. Model kecil tidak boleh dijadikan sumber fakta tunggal.\n\n'
                'Referensi online memilih dari tujuh situs sesuai topik: Wikipedia, Wikibooks, Stack Overflow, MDN, cppreference, PHP Manual dan Python Documentation. Draf jawaban disusun model lokal jika berhasil; cuplikan sumber bukan verifikasi. Dokumentasi diambil dari halaman pengantar terpilih, bukan pencarian seluruh situs. Waktu ambil bukan tanggal pembaruan artikel. Buka artikel dan periksa rujukan aslinya. Lampiran dapat diekstrak lokal menjadi kueri yang Anda setujui; file tidak diunggah. Tidak ada pencarian web umum atau API berbayar.\n\n'
                'Bacakan memakai TTS Android dengan voice Indonesia offline. Informasi teknis disimpan di sini agar ruang chat lebih bersih.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
  }

  Future<void> _open(String link) async {
    final uri = Uri.tryParse(link);
    if (uri == null ||
        uri.scheme != 'https' ||
        !CampusReferenceService.allowedLink(link))
      return;
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication))
        throw Exception('Browser tidak tersedia. Salin tautan sumber.');
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _speak(String text) async {
    try {
      await _service.speak(text);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  String? _starterCode(String question) {
    final q = question.toLowerCase();
    if (!RegExp(r'buat|contoh').hasMatch(q) ||
        !RegExp(r'kode|code|program').hasMatch(q) ||
        !RegExp(r'sederhana|hello|halo dunia').hasMatch(q))
      return null;
    // Do not replace a specific task (e.g. calculator) with an unrelated hello-world.
    final words = q
        .replaceAll(RegExp(r'c\+\+|c#'), '')
        .split(RegExp(r'[^a-z]+'))
        .where((w) => w.isNotEmpty)
        .toSet();
    const allowed = {
      'buat',
      'buatkan',
      'contoh',
      'kode',
      'code',
      'pemrograman',
      'program',
      'sederhana',
      'untuk',
      'dalam',
      'bahasa',
      'php',
      'python',
      'cpp',
      'hello',
      'world',
      'halo',
      'dunia',
      'tolong',
      'dong',
      'saya',
      'dan',
      'penjelasan',
      'jelaskan',
      'nya',
    };
    if (words.any((w) => !allowed.contains(w))) return null;
    final lang = CampusReferenceService.language(question);
    String code;
    String explanation;
    if (lang == 'cpp') {
      code = '#include <iostream>\n\nint main() {\n    std::cout << "Halo, dunia!" << std::endl;\n    return 0;\n}';
      explanation = 'iostream menyediakan keluaran. main adalah titik awal program; std::cout mencetak teks dan return 0 menandakan selesai normal.';
    } else if (lang == 'php') {
      code = '<?php\necho "Halo, dunia!\\n";';
      explanation = 'Tag <?php memulai kode PHP, dan echo mencetak teks. Simpan sebagai halo.php lalu jalankan dengan PHP.';
    } else if (lang == 'python') {
      code = 'print("Halo, dunia!")';
      explanation = 'print menampilkan teks ke layar. Simpan sebagai halo.py dan jalankan menggunakan Python 3.';
    } else {
      return null;
    }
    return 'CONTOH DASAR BAWAAN — bukan hasil generasi AI atau kutipan sumber.\n'
        'Contoh ini untuk permintaan pengantar sederhana; belum dijalankan di perangkat Anda.\n\n'
        '$code\n\n$explanation\n\nKeluaran yang diharapkan: Halo, dunia!\n'
        'Rujukan belajar yang berhasil diambil tersedia di bawah.';
  }

  void _editPrompt(Map<String, String> message) {
    if (_busy) return;
    setState(() {
      _question.text = message['prompt'] ?? message['text'] ?? '';
      _question.selection = TextSelection.collapsed(
        offset: _question.text.length,
      );
      _online = message['mode'] == 'online';
      _path = (message['path'] ?? '').isEmpty ? null : message['path'];
      _name = (message['name'] ?? '').isEmpty ? null : message['name'];
      _kind = message['kind'] ?? 'text';
      _document = message['document'] ?? '';
      _error = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Ubah pertanyaan lalu tekan Kirim. Jawaban lama tetap disimpan. Jika lampiran tidak tersedia, pilih ulang.',
        ),
      ),
    );
  }

  Widget _bubble(Map<String, String> m) {
    final own = m['role'] == 'Anda';
    final online = m['role'] == 'Referensi online';
    final sources = m['sources'] == null
        ? <dynamic>[]
        : jsonDecode(m['sources']!) as List;
    return Align(
      alignment: own ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 620),
        margin: EdgeInsets.fromLTRB(own ? 32 : 0, 6, own ? 0 : 20, 6),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: own ? _navy : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: own ? _navy : const Color(0xFFE0E6EE)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  own
                      ? Icons.person_outline
                      : online
                      ? Icons.travel_explore
                      : Icons.menu_book_outlined,
                  size: 17,
                  color: own ? const Color(0xFFFFCB45) : _navy,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    own
                        ? 'Anda'
                        : online
                        ? 'Referensi online'
                        : 'AI lokal',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: own ? Colors.white : _navy,
                    ),
                  ),
                ),
                if (own)
                  IconButton(
                    tooltip: 'Edit & kirim ulang',
                    onPressed: _busy ? null : () => _editPrompt(m),
                    icon: const Icon(
                      Icons.edit_outlined,
                      color: Color(0xFFFFCB45),
                      size: 19,
                    ),
                  ),
                if (!own)
                  Text(
                    online ? 'SUMBER' : 'BELUM DIVERIFIKASI',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                      color: online
                          ? const Color(0xFF277060)
                          : const Color(0xFF866027),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            SelectableText(
              m['text'] ?? '',
              style: TextStyle(
                fontSize: 15,
                height: 1.5,
                color: own ? Colors.white : const Color(0xFF24354A),
              ),
            ),
            for (final raw in sources)
              Builder(
                builder: (_) {
                  final item = Map<String, dynamic>.from(raw as Map);
                  final when = DateTime.tryParse(
                    item['fetched'] as String? ?? '',
                  )?.toLocal();
                  return Container(
                    margin: const EdgeInsets.only(top: 14),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF4F7FB),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item['title'] as String,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: _navy,
                          ),
                        ),
                        const SizedBox(height: 7),
                        SelectableText(
                          item['excerpt'] as String,
                          style: const TextStyle(height: 1.4, fontSize: 14),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          "${item['source'] ?? 'Sumber'} • diambil ${when?.toString().split('.').first ?? '-'}",
                          style: const TextStyle(
                            fontSize: 10,
                            color: Colors.black54,
                          ),
                        ),
                        Text(
                          item['license'] as String? ??
                              'Lihat atribusi/lisensi di halaman sumber.',
                          style: TextStyle(fontSize: 10, color: Colors.black54),
                        ),
                        TextButton.icon(
                          onPressed: () => _open(item['url'] as String),
                          icon: const Icon(Icons.open_in_new, size: 15),
                          label: const Text('Buka sumber'),
                        ),
                        SelectableText(
                          item['url'] as String,
                          style: const TextStyle(fontSize: 10, color: _navy),
                        ),
                      ],
                    ),
                  );
                },
              ),
            if (!own && !online)
              Wrap(
                children: [
                  TextButton.icon(
                    onPressed: _busy ? null : () => _speak(m['text']!),
                    icon: const Icon(Icons.volume_up_outlined, size: 18),
                    label: const Text('Bacakan'),
                  ),
                  TextButton(
                    onPressed: () async {
                      try {
                        await _service.stopSpeaking();
                      } catch (e) {
                        if (mounted) setState(() => _error = '$e');
                      }
                    },
                    child: const Text('Stop suara'),
                  ),
                ],
              ),
            if ((m['evidence'] ?? '').isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text(
                  'Catatan analisis',
                  style: TextStyle(fontSize: 12),
                ),
                children: [SelectableText(m['evidence']!)],
              ),
          ],
        ),
      ),
    );
  }

  Widget _serviceTab(
      String label,
      IconData icon,
      bool selected,
      VoidCallback onTap,
      ) => Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: _busy ? null : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? const Color(0xFFFFCB45) : Colors.transparent,
              width: 3,
            ),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 17,
              color: _busy
                  ? Colors.grey
                  : selected
                  ? _navy
                  : const Color(0xFF718196),
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: _busy
                      ? Colors.grey
                      : selected
                      ? _navy
                      : const Color(0xFF718196),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      backgroundColor: const Color(0xFFF3F6FA),
      appBar: AppBar(
        backgroundColor: _navy,
        foregroundColor: Colors.white,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Asisten Kampus',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
            ),
            Text(
              'Belajar • Jelajahi • Temukan sumber',
              style: TextStyle(fontSize: 10, color: Color(0xFFFFD66B)),
            ),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            enabled: !_busy,
            onSelected: (v) async {
              if (v == 'info') await _info();
              if (v == 'models') await _modelsDialog();
              if (v == 'clear') {
                try {
                  await _service.stopSpeaking();
                } catch (_) {}
                if (mounted)
                  setState(() {
                    _messages.clear();
                    _error = null;
                  });
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'info', child: Text('Info AI & batasan')),
              PopupMenuItem(value: 'models', child: Text('Kelola model')),
              PopupMenuItem(value: 'clear', child: Text('Hapus percakapan')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              margin: const EdgeInsets.fromLTRB(16, 10, 16, 4),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0xFFDCE3EC))),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _serviceTab(
                      'AI lokal',
                      Icons.phone_android_outlined,
                      !_online,
                          () => _mode(false),
                    ),
                  ),
                  Expanded(
                    child: _serviceTab(
                      'Referensi online',
                      Icons.public,
                      _online,
                          () => _mode(true),
                    ),
                  ),
                ],
              ),
            ),
            if (_online)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 18, vertical: 5),
                child: Text(
                  '7 situs sumber • hasil relevan, bukan verifikasi final',
                  style: TextStyle(fontSize: 11, color: Color(0xFF52657A)),
                ),
              ),
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: [
                  if (_messages.isEmpty && !_busy)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 48,
                        horizontal: 15,
                      ),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: _navy,
                              borderRadius: BorderRadius.circular(24),
                            ),
                            child: const Icon(
                              Icons.menu_book_outlined,
                              color: Color(0xFFFFCB45),
                              size: 32,
                            ),
                          ),
                          const SizedBox(height: 20),
                          const Text(
                            'Ada yang ingin dipelajari?',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: _navy,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _online
                                ? 'Cari topik dengan negara dan tahun yang jelas. Periksa cuplikan dan rujukan artikelnya.'
                                : 'Diskusi ringan atau analisis lampiran. Untuk memeriksa fakta, pilih Referensi online.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              height: 1.5,
                              color: Color(0xFF607084),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ..._messages.map(_bubble),
                  if (_busy)
                    Container(
                      padding: const EdgeInsets.all(16),
                      margin: const EdgeInsets.only(top: 10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const LinearProgressIndicator(color: _navy),
                          const SizedBox(height: 12),
                          Text(
                            '$_status • ${_elapsed}s',
                            style: const TextStyle(fontSize: 12),
                          ),
                          if (_partial.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: SelectableText(
                                'Draf belum final:\n$_partial',
                              ),
                            ),
                          TextButton(
                            onPressed: () {
                              _onlineCancelled = true;
                              _references.cancel();
                              unawaited(_service.cancel());
                            },
                            child: const Text('Batalkan'),
                          ),
                        ],
                      ),
                    ),
                  if (_error != null)
                    Container(
                      margin: const EdgeInsets.only(top: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFEEEE),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Belum berhasil',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Colors.red,
                            ),
                          ),
                          const SizedBox(height: 6),
                          SelectableText(
                            _error!,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF9F3333),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (_name != null)
              ListTile(
                dense: true,
                title: Text(
                  _name!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                    _path = null;
                    _name = null;
                    _kind = 'text';
                    _document = '';
                  }),
                  icon: const Icon(Icons.close),
                ),
              ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: _question,
                    enabled: !_busy,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 800,
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: _online
                          ? 'Cari sumber suatu topik...'
                          : 'Tulis pertanyaan...',
                      filled: true,
                      fillColor: const Color(0xFFF3F6FA),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 13,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 9),
                  Row(
                    children: [
                      TextButton.icon(
                        onPressed: _busy ? null : _pick,
                        style: TextButton.styleFrom(
                          foregroundColor: _navy,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        icon: const Icon(Icons.attach_file, size: 19),
                        label: const Text(
                          'Lampiran',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const Spacer(),
                      FilledButton.icon(
                        onPressed: _busy ? null : _send,
                        style: FilledButton.styleFrom(
                          backgroundColor: _navy,
                          foregroundColor: const Color(0xFFFFCB45),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 21,
                            vertical: 13,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9),
                          ),
                        ),
                        icon: const Icon(Icons.send_outlined, size: 17),
                        label: const Text(
                          'Kirim',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
