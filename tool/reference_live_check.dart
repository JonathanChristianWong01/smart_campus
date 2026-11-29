import 'package:mulia_smart_campus/services/campus_reference_service.dart';

void expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}

Future<void> main(List<String> args) async {
  expect(CampusReferenceService.language('buatkan code C++ sederhana') == 'cpp',
      'C++');
  expect(CampusReferenceService.language('belajar C#') == 'csharp', 'C#');
  expect(CampusReferenceService.language('contoh PHP') == 'php', 'PHP');
  expect(
      CampusReferenceService.language('belajar Python') == 'python', 'Python');
  expect(CampusReferenceService.topic('contoh C++') == 'C++ programming',
      'symbol preservation');
  expect(!CampusReferenceService.allowedLink('http://docs.python.org/3/'),
      'HTTPS only');
  expect(
      !CampusReferenceService.allowedLink('https://docs.python.org.evil.test/'),
      'exact host');
  expect(!CampusReferenceService.allowedLink('https://user@www.php.net/'),
      'userinfo');
  expect(CampusReferenceService.allowedLink('https://www.php.net/manual/en/'),
      'PHP allow');
  expect(
      CampusReferenceService.plain(
          '<script>bad()</script><p>Hello &amp; hi</p>') ==
          'Hello & hi',
      'HTML strip');
  print('PASS: 10 checks');
  if (args.contains('--live')) {
    for (final q in [
      'contoh sederhana Python',
      'contoh sederhana PHP',
      'buatkan code sederhana C++'
    ]) {
      final s = CampusReferenceService();
      final results = await s.search(q);
      print('LIVE $q: ${results.length} results');
      for (final r in results) {
        print('  ${r['source']}: ${r['url']} (${r['excerpt']!.length} chars)');
      }
      for (final n in s.notices) {
        print('  NOTICE $n');
      }
      s.cancel();
    }
  }
}
