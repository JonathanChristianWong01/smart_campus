import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mulia_smart_campus/screens/about_screen.dart';
void main() {
  testWidgets('requested sections hidden and updates remain visible at narrow width', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AboutScreen())));
    expect(find.text('Pembuat Aplikasi'), findsNothing);
    for(final value in ['Jonathan Christian Wong','2411015','IFB5A','Teknologi Aplikasi Bergerak']) {
      expect(find.text(value), findsNothing);
    }
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('Pembaruan Smart Campus'), 250);
    expect(find.text('Pembaruan Smart Campus'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('Yang diperbarui'), 100);
    expect(find.textContaining('PHP Manual'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('Fitur Smart Campus'), 250);
    expect(find.text('Fitur Smart Campus'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('info-buka-dicoding')), 250);
    expect(find.byKey(const ValueKey('info-buka-dicoding')), findsOneWidget);
    expect(find.text('Teknologi & Fitur'), findsNothing);
    expect(find.text('Pembuat Aplikasi'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
