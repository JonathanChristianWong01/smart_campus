import 'package:flutter_test/flutter_test.dart';
import '../lib/services/campus_reference_service.dart';

void main() {
  final time = DateTime.utc(2026, 10, 4);
  test('HTTPS endpoint and query encoded; only question sent', () {
    final u = CampusReferenceService.searchUri('Presiden Indonesia & tahun');
    expect(u.scheme, 'https');
    expect(u.host, 'id.wikipedia.org');
    expect(u.queryParameters['gsrsearch'], 'Presiden Indonesia & tahun');
    expect(u.queryParameters.containsKey('document'), isFalse);
  });
  test('empty results never become a verified answer', () {
    expect(CampusReferenceService.parse({}, time), isEmpty);
  });
  test('sorts sources and constructs trusted host URLs', () {
    final result = CampusReferenceService.parse({
      'query': {
        'pages': [
          {'title': 'Dua', 'extract': 'Data dua', 'index': 2},
          {'title': 'Satu & dua', 'extract': 'Data satu', 'index': 1},
        ],
      },
    }, time);
    expect(result.first['title'], 'Satu & dua');
    expect(result.first['fetched'], time.toIso8601String());
    expect(Uri.parse(result.first['url']!).host, 'id.wikipedia.org');
  });
  test('omits empty extracts and caps result count/text', () {
    final result = CampusReferenceService.parse({
      'query': {
        'pages': List.generate(
          8,
              (i) => {
            'title': 'Judul $i',
            'extract': List.filled(2000, 'x').join(),
            'index': i,
          },
        ),
      },
    }, time);
    expect(result.length, 3);
    expect(result.first['excerpt']!.length, 1800);
    expect(
      CampusReferenceService.parse({
        'query': {
          'pages': [
            {'title': 'Kosong', 'extract': ''},
          ],
        },
      }, time),
      isEmpty,
    );
  });
  test('invalid/empty query fails without a request', () async {
    final service = CampusReferenceService();
    await expectLater(service.search(' '), throwsException);
    service.cancel();
  });
}
