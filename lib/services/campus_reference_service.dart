import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Opt-in retrieval only. Never uploads documents/media or generates a verified label.
class CampusReferenceService {
  static Uri searchUri(String query) =>
      Uri.https('id.wikipedia.org', '/w/api.php', {
        'action': 'query',
        'generator': 'search',
        'gsrsearch': query.trim(),
        'gsrlimit': '3',
        'gsrnamespace': '0',
        'prop': 'extracts',
        'exintro': '1',
        'explaintext': '1',
        'exchars': '1400',
        'format': 'json',
        'formatversion': '2',
      });
  static List<Map<String, String>> parse(
      Map<String, dynamic> data,
      DateTime fetched,
      ) {
    final query = data['query'];
    if (query is! Map || query['pages'] is! List) return [];
    final pages = (query['pages'] as List).whereType<Map>().toList();
    pages.sort(
          (a, b) =>
          (a['index'] as num? ?? 999).compareTo(b['index'] as num? ?? 999),
    );
    return pages
        .take(3)
        .where(
          (p) =>
      p['title'] is String &&
          p['extract'] is String &&
          (p['extract'] as String).trim().isNotEmpty,
    )
        .map((p) {
      final title = p['title'] as String;
      final raw = p['extract'] as String;
      return <String, String>{
        'title': title,
        'excerpt': raw.substring(0, raw.length.clamp(0, 1800)),
        'url': Uri.https(
          'id.wikipedia.org',
          '/wiki/${title.replaceAll(' ', '_')}',
        ).toString(),
        'fetched': fetched.toUtc().toIso8601String(),
      };
    })
        .toList();
  }

  HttpClient? _active;
  void cancel() {
    _active?.close(force: true);
    _active = null;
  }

  Future<List<Map<String, String>>> search(String question) async {
    final q = question.trim();
    if (q.isEmpty || q.length > 800)
      throw Exception('Tulis pertanyaan 1–800 karakter.');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..userAgent = 'SmartCampus-ReferenceReader/1.0';
    _active = client;
    try {
      return await (() async {
        final request = await client.getUrl(searchUri(q));
        request.followRedirects = false;
        request.headers.set(HttpHeaders.acceptHeader, 'application/json');
        final response = await request.close();
        if (response.statusCode != 200)
          throw Exception(
            'Sumber merespons HTTP ${response.statusCode}. Coba lagi nanti.',
          );
        final bytes = <int>[];
        await for (final chunk in response) {
          if (bytes.length + chunk.length > 2 * 1024 * 1024)
            throw Exception('Respons sumber terlalu besar.');
          bytes.addAll(chunk);
        }
        final decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is! Map<String, dynamic>)
          throw Exception('Format sumber tidak dikenali.');
        if (decoded.containsKey('error'))
          throw Exception(
            'Pencarian sumber ditolak. Coba kata kunci lebih singkat.',
          );
        return parse(decoded, DateTime.now());
      })().timeout(const Duration(seconds: 25));
    } on TimeoutException {
      throw Exception(
        'Pencarian melewati 25 detik. Periksa koneksi; tidak dialihkan diam-diam ke jawaban lokal.',
      );
    } on SocketException {
      throw Exception(
        'Sumber tidak terhubung atau pencarian dibatalkan. Periksa internet.',
      );
    } finally {
      client.close(force: true);
      if (identical(_active, client)) _active = null;
    }
  }
}
