import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/widgets/home_service_shortcuts.dart';
void main() {
  testWidgets('only three retained services, correct callbacks', (tester) async {
    int web=0, dicoding=0, ai=0;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:HomeServiceShortcuts(
      onWeb:()=>web++,onDicoding:()=>dicoding++,onAssistant:()=>ai++,
    ))));
    for(final title in ['Kurikulum','Kompiler','Repositori']) { expect(find.text(title),findsNothing); }
    for(final key in ['web','dicoding','assistant']) {
      await tester.tap(find.byKey(ValueKey('home-service-$key')));await tester.pump();
    }
    expect([web,dicoding,ai],[1,1,1]);
    expect(find.text('Web Akademik'),findsOneWidget);
    expect(find.text('Dicoding'),findsOneWidget);
    expect(find.text('Asisten Kampus'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('compact list fits width 320 and larger text', (tester) async {
    tester.view.physicalSize=const Size(320,800);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:MediaQuery(
      data:const MediaQueryData(textScaler:TextScaler.linear(1.5)),
      child:HomeServiceShortcuts(onWeb:(){},onDicoding:(){},onAssistant:(){}),
    ))));
    expect(tester.takeException(),isNull);
    expect(find.byType(InkWell),findsNWidgets(3));
    await tester.pumpWidget(const SizedBox());
  });
}
