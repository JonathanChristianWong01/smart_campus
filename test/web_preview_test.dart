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
  testWidgets('Identitas pembuat paling atas pada Info di 320 px',
          (WidgetTester tester) async {
        tester.view.physicalSize = const Size(320, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
            const MaterialApp(home: Scaffold(body: AboutScreen())));
        await tester.pumpAndSettle();
        expect(find.text('Jonathan Christian Wong'), findsOneWidget);
        expect(find.text('2411015'), findsOneWidget);
        expect(find.text('IFB5A'), findsOneWidget);
        expect(find.text('Teknologi Aplikasi Bergerak'), findsOneWidget);
        final scrollable = find.descendant(
            of: find.byType(AboutScreen), matching: find.byType(Scrollable));
        expect(scrollable, findsOneWidget);
        final position = tester.state<ScrollableState>(scrollable).position;
        expect(position.pixels, 0);
        final creatorY =
            tester.getTopLeft(find.text('Pembuat Aplikasi')).dy + position.pixels;
        final summary = find.text('Ringkasan Kurikulum');
        // ListView builds children lazily. Scroll before querying a distant widget.
        await tester.scrollUntilVisible(summary, 250,
            scrollable: scrollable, maxScrolls: 40);
        await tester.pumpAndSettle();
        expect(summary, findsOneWidget);
        final summaryY = tester.getTopLeft(summary).dy + position.pixels;
        expect(creatorY, lessThan(summaryY));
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
