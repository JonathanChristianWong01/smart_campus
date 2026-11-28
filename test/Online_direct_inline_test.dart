import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/screens/campus_ai_screen.dart';
import '../lib/services/campus_reference_service.dart';

class FakeReferences extends CampusReferenceService {
  final queries = <String>[];
  @override
  Future<List<Map<String, String>>> search(String question) async {
    queries.add(question);
    if (question.contains('kosong')) return [];
    return [
      {
        'title': question.contains('python') ? 'Python' : 'C++',
        'source': 'Wikipedia',
        'excerpt': question.contains('python')
            ? 'Python: HASIL_REVISI_BARU'
            : 'C++ adalah bahasa pemrograman komputer.',
        'url': 'https://id.wikipedia.org/wiki/C++',
        'fetched': DateTime.now().toUtc().toIso8601String(),
        'license': 'Kontributor Wikipedia; CC BY-SA',
      }
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late FakeReferences refs;
  late List<String> calls;
  setUp(() async {
    refs = FakeReferences();
    calls = [];
    temp = await Directory.systemTemp.createTemp('online-direct-');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
            (c) async => temp.path);
    messenger.setMockMethodCallHandler(const MethodChannel('campus_vision'),
            (c) async {
          calls.add(c.method);
          return null;
        });
  });
  tearDown(() async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), null);
    messenger.setMockMethodCallHandler(
        const MethodChannel('campus_vision'), null);
    await temp.delete(recursive: true);
  });
  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester
        .pumpWidget(MaterialApp(home: CampusAiScreen(references: refs)));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Referensi online'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Setuju'));
    await tester.pumpAndSettle();
  }

  Future<void> send(WidgetTester tester, String q) async {
    await tester.enterText(find.byType(TextField).last, q);
    await tester.tap(find.text('Kirim'));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'online directly quotes source without local inference; banner hidden',
          (tester) async {
        await open(tester);
        await send(tester, 'apa itu c++');
        expect(refs.queries, ['apa itu c++']);
        expect(calls.where((c) => c == 'infer' || c == 'inferText'), isEmpty);
        expect(find.textContaining('Draf jawaban model lokal'), findsNothing);
        expect(find.textContaining('7 situs sumber •'), findsNothing);
        expect(find.textContaining('Dari Wikipedia — C++'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
  testWidgets(
      'pencil edits original bubble, cancel preserves text, resend replaces turn',
          (tester) async {
        await open(tester);
        await send(tester, 'apa itu c++');
        await tester.drag(find.byType(ListView).first, const Offset(0, 1500));
        await tester.pumpAndSettle();
        final pencil = find.byTooltip('Edit & kirim ulang').first;
        await tester.ensureVisible(pencil);
        await tester.tap(pencil);
        await tester.pumpAndSettle();
        final editor = find.byKey(const ValueKey('inline-prompt-editor'));
        expect(editor, findsOneWidget);
        final field = tester.widget<TextField>(editor);
        expect(field.decoration!.filled, isTrue);
        expect(field.decoration!.fillColor, const Color(0xFF173F63));
        expect(field.style!.color, Colors.white);
        expect(field.cursorColor, const Color(0xFFFFCB45));
        expect(
            tester.widget<TextField>(find.byType(TextField).last).controller!.text,
            '');
        await tester.enterText(editor, 'batal edit');
        await tester.tap(find.text('Batal'));
        await tester.pumpAndSettle();
        expect(editor, findsNothing);
        await tester.ensureVisible(pencil);
        await tester.tap(pencil);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(editor).controller!.text, 'apa itu c++');
        await tester.enterText(editor, 'apa itu python');
        await tester.tap(find.text('Kirim ulang'));
        await tester.pumpAndSettle();
        expect(refs.queries, ['apa itu c++', 'apa itu python']);
        expect(find.textContaining('HASIL_REVISI_BARU'), findsNWidgets(2));
        expect(find.textContaining('C++ adalah bahasa pemrograman komputer.'),
            findsNothing);
        expect(editor, findsNothing);
        await tester.drag(find.byType(ListView).first, const Offset(0, 1500));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Edit & kirim ulang'), findsOneWidget);
        expect(calls.where((c) => c == 'infer' || c == 'inferText'), isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
  testWidgets(
      'code requests not disguised as generated code; empty results honest',
          (tester) async {
        await open(tester);
        await send(tester, 'buatkan kode C++ untuk game sederhana');
        expect(
            find.textContaining('bukan menghasilkan program baru'), findsOneWidget);
        await send(tester, 'kosong');
        expect(find.textContaining('Belum ditemukan rujukan'), findsOneWidget);
        expect(calls.where((c) => c == 'infer' || c == 'inferText'), isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
}
