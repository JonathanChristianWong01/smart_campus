import 'package:flutter_test/flutter_test.dart';
import 'package:mulia_smart_campus/services/campus_reference_service.dart';

void main() {
  group('CampusReferenceService — API saat ini', () {
    test('mengizinkan HTTPS hanya pada host referensi terdaftar', () {
      for (final host in CampusReferenceService.hosts) {
        expect(CampusReferenceService.allowedLink('https://$host/'), isTrue);
      }
      for (final url in [
        'http://id.wikipedia.org/wiki/Test',
        'https://example.com/',
        'https://id.wikipedia.org.example.com/',
        'https://user:password@id.wikipedia.org/',
        'file:///tmp/document.txt',
        '/wiki/Test',
        'bukan url',
      ]) {
        expect(CampusReferenceService.allowedLink(url), isFalse, reason: url);
      }
    });

    test('membedakan C++ dan C# serta bahasa lain', () {
      const queries = {
        'contoh C++ perulangan': 'cpp',
        'belajar cpp': 'cpp',
        'contoh C# fungsi': 'csharp',
        'C Sharp programming': 'csharp',
        'kode PHP': 'php',
        'belajar Python': 'python',
        'JavaScript': 'web',
        'HTML CSS': 'web',
        'Presiden Indonesia': '',
      };
      for (final entry in queries.entries) {
        expect(CampusReferenceService.language(entry.key), entry.value);
      }
    });

    test('topik mempertahankan bahasa dan detail permintaan', () {
      expect(CampusReferenceService.topic('buatkan contoh kode C++ perulangan'),
          'C++ programming loop');
      expect(CampusReferenceService.topic('contoh C# fungsi'),
          'C Sharp programming function');
      expect(CampusReferenceService.topic('buatkan Python kamus'),
          'Python programming dictionary');
      expect(CampusReferenceService.topic('  Presiden Indonesia & tahun  '),
          'Presiden Indonesia & tahun');
    });

    test('pembersihan HTML membuang script dan navigasi', () {
      expect(
        CampusReferenceService.plain(
            '<nav>Menu</nav><script>alert(1)</script><style>x{}</style>'
                '<main><p>A &amp; B</p><p>&lt;kode&gt; &quot;x&quot; &#39;y&#39;</p></main>'),
        'A & B <kode> "x" \'y\'',
      );
    });

    test('clip membatasi teks tanpa menambah teks buatan', () {
      expect(CampusReferenceService.clip('abcdef', 3), 'abc');
      expect(CampusReferenceService.clip('abc', 3), 'abc');
      expect(CampusReferenceService.clip('ab', 3), 'ab');
      expect(CampusReferenceService.clip('', 3), '');
    });

    test('kueri kosong atau melebihi 800 karakter ditolak', () async {
      final service = CampusReferenceService();
      addTearDown(service.cancel);
      for (final query in ['', '   ', List.filled(801, 'x').join()]) {
        await expectLater(service.search(query), throwsException);
      }
      expect(service.notices, isEmpty);
    });

    test('cancel aman dipanggil berulang tanpa permintaan aktif', () {
      final service = CampusReferenceService();
      expect(() {
        service.cancel();
        service.cancel();
      }, returnsNormally);
    });
  });
}
