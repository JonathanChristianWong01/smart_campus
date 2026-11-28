import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Seven source adapters. No model API, no file upload, no fabricated citations.
class CampusReferenceService {
  static const hosts = <String>{
    'id.wikipedia.org',
    'en.wikibooks.org',
    'api.stackexchange.com',
    'stackoverflow.com',
    'developer.mozilla.org',
    'en.cppreference.com',
    'www.php.net',
    'docs.python.org',
  };
  static bool allowedLink(String value) {
    final u = Uri.tryParse(value);
    return u != null &&
        u.scheme == 'https' &&
        hosts.contains(u.host) &&
        u.userInfo.isEmpty;
  }

  static String language(String q) {
    final s = q.toLowerCase();
    if (s.contains('c++') || s.contains('cpp')) return 'cpp';
    if (s.contains('c#') || s.contains('c sharp')) return 'csharp';
    if (RegExp(r'\bphp\b').hasMatch(s)) return 'php';
    if (RegExp(r'\bpython\b').hasMatch(s)) return 'python';
    if (RegExp(r'\b(javascript|html|css)\b').hasMatch(s)) return 'web';
    return '';
  }

  static String topic(String q) {
    final lang = language(q);
    if (lang.isEmpty) return q.trim();
    final base = {
      'cpp': 'C++ programming',
      'csharp': 'C Sharp programming',
      'php': 'PHP programming',
      'python': 'Python programming',
      'web': 'JavaScript HTML CSS',
    }[lang]!;
    var detail = q
        .toLowerCase()
        .replaceAll(RegExp(r'c\+\+|c#|c sharp'), ' ')
        .replaceAll(
      RegExp(
        r'\b(buatkan|buat|contoh|kode|code|pemrograman|program|sederhana|untuk|dalam|bahasa|php|python|cpp|javascript|html|css|tolong|dong|saya|belajar)\b',
      ),
      ' ',
    )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    const translations = {
      'perulangan': 'loop',
      'percabangan': 'conditional',
      'fungsi': 'function',
      'daftar': 'list',
      'kamus': 'dictionary',
    };
    translations.forEach((key, value) {
      detail = detail.replaceAll(RegExp('\\b$key\\b'), value);
    });
    return detail.isEmpty ? base : '$base $detail';
  }

  static String plain(String html) => html
      .replaceAll(
    RegExp(
      r'<(script|style|nav|header|footer)\b[^>]*>[\s\S]*?</\1>',
      caseSensitive: false,
    ),
    ' ',
  )
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  static String clip(String s, int n) => s.length <= n ? s : s.substring(0, n);
  final _clients = <HttpClient>{};
  final notices = <String>[];
  int _generation = 0;
  void cancel() {
    _generation++;
    for (final c in _clients.toList()) {
      c.close(force: true);
    }
    _clients.clear();
  }

  Future<String> _get(Uri uri) async {
    if (!allowedLink(uri.toString())) throw Exception('Host ditolak');
    final c = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..autoUncompress = true
      ..userAgent = 'SmartCampusReferenceReader/2.0';
    _clients.add(c);
    try {
      return await (() async {
        final request = await c.getUrl(uri);
        request.followRedirects = false;
        final response = await request.close();
        if (response.statusCode != 200)
          throw Exception('HTTP ${response.statusCode}');
        final bytes = <int>[];
        await for (final chunk in response) {
          if (bytes.length + chunk.length > 2 * 1024 * 1024)
            throw Exception('Respons lebih dari 2 MiB');
          bytes.addAll(chunk);
        }
        return utf8.decode(bytes, allowMalformed: true);
      })().timeout(const Duration(seconds: 18));
    } finally {
      c.close(force: true);
      _clients.remove(c);
    }
  }

  Map<String, String> _item(
      String source,
      String title,
      String url,
      String excerpt,
      String license,
      ) => {
    'source': source,
    'title': title,
    'url': url,
    'excerpt': clip(excerpt, 1400),
    'license': license,
    'fetched': DateTime.now().toUtc().toIso8601String(),
  };
  Future<List<Map<String, String>>> _wiki(
      String host,
      String source,
      String q,
      ) async {
    final raw = await _get(
      Uri.https(host, '/w/api.php', {
        'action': 'query',
        'generator': 'search',
        'gsrsearch': q,
        'gsrlimit': '2',
        'gsrnamespace': '0',
        'prop': 'extracts',
        'exintro': '1',
        'explaintext': '1',
        'exchars': '1400',
        'format': 'json',
        'formatversion': '2',
      }),
    );
    final data = jsonDecode(raw) as Map<String, dynamic>;
    if (data['error'] != null) throw Exception('API menolak kueri');
    final query = data['query'];
    if (query is! Map || query['pages'] is! List) return [];
    return (query['pages'] as List)
        .whereType<Map>()
        .where((p) => (p['extract'] ?? '').toString().trim().isNotEmpty)
        .map(
          (p) => _item(
        source,
        p['title'].toString(),
        Uri.https(
          host,
          '/wiki/${p['title'].toString().replaceAll(' ', '_')}',
        ).toString(),
        p['extract'].toString(),
        'Kontributor $source; CC BY-SA, lihat lisensi dan riwayat halaman.',
      ),
    )
        .toList();
  }

  Future<List<Map<String, String>>> _stack(String q) async {
    final data = jsonDecode(
      await _get(
        Uri.https('api.stackexchange.com', '/2.3/search/advanced', {
          'site': 'stackoverflow',
          'q': q,
          'tagged':
          {
            'cpp': 'c++',
            'csharp': 'c#',
            'python': 'python',
            'php': 'php',
            'web': 'javascript',
          }[language(q)] ??
              '',
          'pagesize': '2',
          'sort': 'relevance',
          'filter': 'withbody',
        }),
      ),
    ) as Map<String, dynamic>;
    if (data['error_id'] != null) throw Exception('API menolak permintaan');
    return ((data['items'] as List?) ?? [])
        .whereType<Map>()
        .map(
          (p) => _item(
        'Stack Overflow',
        plain(p['title'].toString()),
        p['link'].toString(),
        plain(p['body'].toString()),
        'Penulis: ${plain(((p['owner'] as Map?)?['display_name'] ?? 'lihat halaman').toString())}; lisensi ${p['content_license'] ?? 'lihat halaman'}; cuplikan pertanyaan, bukan jawaban terverifikasi.',
      ),
    )
        .toList();
  }

  Future<List<Map<String, String>>> _doc(
      String source,
      String url,
      String license,
      ) async {
    final html = await _get(Uri.parse(url));
    final main =
        RegExp(
          r'<main\b[^>]*>([\s\S]*?)</main>',
          caseSensitive: false,
        ).firstMatch(html)?.group(1) ??
            RegExp(
              r'<article\b[^>]*>([\s\S]*?)</article>',
              caseSensitive: false,
            ).firstMatch(html)?.group(1) ??
            RegExp(
              r'<body\b[^>]*>([\s\S]*?)</body>',
              caseSensitive: false,
            ).firstMatch(html)?.group(1) ??
            '';
    final text = plain(main);
    if (text.length < 60) throw Exception('Teks halaman belum dapat dibaca');
    return [
      _item(source, '$source — dokumentasi pengantar', url, text, license),
    ];
  }

  Future<List<Map<String, String>>> search(String question) async {
    final q = question.trim();
    if (q.isEmpty || q.length > 800)
      throw Exception('Kueri harus 1–800 karakter.');
    notices.clear();
    final generation = _generation;
    final lang = language(q);
    final query = topic(q);
    Future<List<Map<String, String>>> safe(
        String name,
        Future<List<Map<String, String>>> Function() action,
        ) async {
      try {
        return await action();
      } catch (e) {
        if (generation == _generation) notices.add('$name tidak tersedia: $e');
        return [];
      }
    }

    final jobs = <Future<List<Map<String, String>>>>[
      safe(
        'Wikipedia',
            () => _wiki(
          'id.wikipedia.org',
          'Wikipedia',
          lang == 'cpp' ? 'C++' : query,
        ),
      ),
      safe('Wikibooks', () => _wiki('en.wikibooks.org', 'Wikibooks', query)),
    ];
    if (lang.isNotEmpty) jobs.add(safe('Stack Overflow', () => _stack(query)));
    if (lang == 'cpp')
      jobs.add(
        safe(
          'cppreference',
              () => _doc(
            'cppreference',
            'https://en.cppreference.com/w/cpp/language.html',
            'Kontributor cppreference; CC BY-SA dan ketentuan kode, lihat halaman.',
          ),
        ),
      );
    if (lang == 'web')
      jobs.add(
        safe(
          'MDN',
              () => _doc(
            'MDN Web Docs',
            'https://developer.mozilla.org/en-US/docs/Web/JavaScript/Guide/Introduction',
            'Kontributor MDN; CC BY-SA, ketentuan kode lihat halaman.',
          ),
        ),
      );
    if (lang == 'php')
      jobs.add(
        safe(
          'PHP',
              () => _doc(
            'PHP Manual',
            'https://www.php.net/manual/en/tutorial.firstpage.php',
            'PHP Documentation Group; ketentuan PHP Manual, lihat halaman.',
          ),
        ),
      );
    if (lang == 'python')
      jobs.add(
        safe(
          'Python',
              () => _doc(
            'Python Documentation',
            'https://docs.python.org/3/tutorial/introduction.html',
            'Python Software Foundation; PSF License dan ketentuan contoh kode, lihat halaman.',
          ),
        ),
      );
    final groups = await Future.wait(jobs);
    if (generation != _generation) throw Exception('Pencarian dibatalkan.');
    final items = groups
        .expand((g) => g)
        .where((p) => allowedLink(p['url']!))
        .where((p) {
      if (lang.isEmpty) return true;
      final t = p['title']!.toLowerCase();
      if (lang == 'cpp' && (t.contains('c sharp') || t.contains('c#')))
        return false;
      // Language-tagged Stack Overflow results and curated docs are already scoped.
      if (p['source'] != 'Wikipedia' && p['source'] != 'Wikibooks')
        return true;
      if (lang == 'cpp') return t.contains('c++') || t.contains('cpp');
      if (lang == 'csharp')
        return t.contains('c sharp') || t.contains('c#');
      if (lang == 'python') return t.contains('python');
      if (lang == 'php') return t.contains('php');
      return t.contains('javascript') ||
          t.contains('html') ||
          t.contains('css');
    })
        .toList();
    return items;
  }
}
