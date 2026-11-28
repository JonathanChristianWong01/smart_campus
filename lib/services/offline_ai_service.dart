import 'dart:io';
import 'package:fllama/fllama.dart';
import 'offline_ai_policy.dart';

class OfflineAiService {
  final Fllama _engine = Fllama.instance()!;
  double? _id;
  bool busy = false;
  OfflineAiProfile profile = OfflineAiProfile.light;
  bool get loaded => _id != null;

  Future<void> load(String path, OfflineAiProfile config) async {
    if (busy) throw Exception('Mesin AI sedang sibuk.');
    if (!Platform.isAndroid) throw Exception('Paket ini ditujukan untuk Android, bukan web/Windows.');
    busy = true;
    try {
      await _release();
      final result = await _engine.initContext(path, nCtx: config.context,
          nBatch: 64, nThreads: config.threads, nGpuLayers: 0,
          useMlock: false, useMmap: true, emitLoadProgress: false);
      final raw = result?['contextId'];
      final id = raw is num ? raw.toDouble() : double.tryParse('$raw');
      if (id == null) throw Exception('Mesin gagal memuat GGUF. Coba model rekomendasi.');
      _id = id;
      profile = config;
    } finally { busy = false; }
  }

  Future<String> answer(String question, String document) async {
    if (busy || _id == null) throw Exception('Muat model terlebih dahulu.');
    busy = true;
    try {
      String excerpt = selectOfflineExcerpt(document, question);
      String prompt = offlinePrompt(question, excerpt);
      while (true) {
        final result = await _engine.tokenize(_id!, text: prompt);
        final tokens = result?['tokens'];
        if (tokens is! List) throw Exception('Tokenizer gagal. Model tidak kompatibel.');
        if (tokens.length + profile.output + 48 <= profile.context) break;
        if (excerpt.isEmpty) throw Exception('Pertanyaan terlalu panjang untuk profil ini. Singkatkan pertanyaan.');
        excerpt = excerpt.substring(0, (excerpt.length - 150).clamp(0, excerpt.length));
        prompt = offlinePrompt(question, excerpt);
      }
      final result = await _engine.completion(_id!, prompt: prompt,
          nPredict: profile.output, nThreads: profile.threads,
          temperature: 0.35, topP: 0.9, penaltyRepeat: 1.1,
          stop: ['<|im_end|>', '<|im_start|>', '<|endoftext|>']);
      final text = result?['text'];
      if (text is! String || text.trim().isEmpty) {
        throw Exception('Tidak ada jawaban teks. Coba pertanyaan singkat atau muat ulang model.');
      }
      return text.trim();
    } finally { busy = false; }
  }

  Future<void> stop() async {
    if (_id != null && busy) await _engine.stopCompletion(contextId: _id!);
  }
  Future<void> _release() async {
    final id = _id; _id = null;
    if (id != null) await _engine.releaseContext(id);
  }
  Future<void> close() async {
    if (busy) throw Exception('Tunggu proses berhenti sebelum melepas model.');
    await _release();
  }
}
