import 'package:flutter_test/flutter_test.dart';
import 'package:mulia_smart_campus/services/campus_reference_service.dart';

void main() {
  test('reference smoke checks without live network', () {
    expect(
        CampusReferenceService.language('buatkan code C++ sederhana'), 'cpp');
    expect(CampusReferenceService.language('belajar C#'), 'csharp');
    expect(CampusReferenceService.language('contoh PHP'), 'php');
    expect(CampusReferenceService.language('belajar Python'), 'python');
    expect(CampusReferenceService.topic('contoh C++'), 'C++ programming');
    expect(CampusReferenceService.allowedLink('http://docs.python.org/3/'),
        isFalse);
    expect(
        CampusReferenceService.allowedLink(
            'https://docs.python.org.evil.test/'),
        isFalse);
    expect(CampusReferenceService.allowedLink('https://user@www.php.net/'),
        isFalse);
    expect(CampusReferenceService.allowedLink('https://www.php.net/manual/en/'),
        isTrue);
    expect(
        CampusReferenceService.plain(
            '<script>bad()</script><p>Hello &amp; hi</p>'),
        'Hello & hi');
  });
}
