import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mulia_smart_campus/screens/about_screen.dart';
import 'package:mulia_smart_campus/screens/web_playground_screen.dart';
import 'package:mulia_smart_campus/utils/web_preview_document.dart';

void main() {
  test('Preview terisolasi dan isi editor tidak menutup script bootstrap', () {
    final String result = buatDokumenPreview(
        '<h1>Tebal</h1>', 'h1{font-weight:900}', 'const a = "</script>";');
    expect(result, contains('sandbox="allow-scripts"'));
    expect(result, isNot(contains('allow-same-origin')));
    expect(result, contains('font-weight:900'));
    expect(result, contains(r'\u003c/script'));
  });
  testWidgets('Info ringkas menyembunyikan dua bagian pada lebar 320 px',
          (WidgetTester tester) async {
        tester.view.physicalSize = const Size(320, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
            const MaterialApp(home: Scaffold(body: AboutScreen())));
        await tester.pumpAndSettle();
        expect(find.text('Smart Campus'), findsOneWidget);
        expect(find.text('Pembuat Aplikasi'), findsNothing);
        for (final value in ['Jonathan Christian Wong', '2411015', 'IFB5A', 'Teknologi Aplikasi Bergerak']) {
          expect(find.text(value), findsNothing);
        }
        final scrollable = find.descendant(
            of: find.byType(AboutScreen), matching: find.byType(Scrollable));
        await tester.scrollUntilVisible(find.text('Ringkasan Kurikulum'), 250,
            scrollable: scrollable, maxScrolls: 40);
        expect(find.text('Ringkasan Kurikulum'), findsOneWidget);
        await tester.scrollUntilVisible(find.text('Fitur Smart Campus'), 250);
        expect(find.text('Fitur Smart Campus'), findsOneWidget);
        await tester.scrollUntilVisible(find.byKey(const ValueKey('info-buka-dicoding')), 250,
            scrollable: scrollable, maxScrolls: 40);
        expect(find.byKey(const ValueKey('info-buka-dicoding')), findsOneWidget);
        expect(find.text('Teknologi & Fitur'), findsNothing);
        await tester.scrollUntilVisible(find.text('Panduan Singkat'), 150,
            scrollable: scrollable, maxScrolls: 40);
        expect(find.text('Panduan Singkat'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
  testWidgets('Tab editor web menyimpan kode saat berpindah pada 320 px',
          (WidgetTester tester) async {
        tester.view.physicalSize = const Size(320, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(const MaterialApp(home: WebPlaygroundScreen()));
        expect(find.byType(ChoiceChip), findsNWidgets(4));
        expect(find.widgetWithText(ChoiceChip, 'HTML'), findsNothing);
        expect(find.widgetWithText(ChoiceChip, 'CSS'), findsNothing);
        expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
            contains('<style>'));
        expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
            contains('<script>'));
        await tester.enterText(find.byType(TextField), '<b>Jonathan 123</b>');
        await tester.tap(find.widgetWithText(ChoiceChip, 'PHP'));
        await tester.pump();
        expect(find.byType(TextField), findsOneWidget);
        await tester.tap(find.widgetWithText(ChoiceChip, 'JavaScript'));
        await tester.pump();
        expect(find.text('<b>Jonathan 123</b>'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
}
