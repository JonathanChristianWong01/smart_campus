import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/screens/campus_ai_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('ui-ai-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
          (c) async => temp.path,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('campus_vision'),
          (c) async => null,
    );
  });
  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('campus_vision'), null);
    await temp.delete(recursive: true);
  });
  testWidgets('clean idle screen at 360 width; technical banner hidden', (
      tester,
      ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: CampusAiScreen()));
    await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Asisten Kampus'), findsOneWidget);
    expect(find.text('Lampiran'), findsOneWidget);
    expect(find.text('Kirim'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.byIcon(Icons.auto_awesome), findsNothing);
    expect(find.text('Ruang Dokumen'), findsNothing);
    expect(find.text('Ada yang ingin dipelajari?'), findsOneWidget);
    expect(find.textContaining('Model: Qwen'), findsNothing);
    expect(find.textContaining('Selesai. Model dilepas'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
  testWidgets('online mode requires explicit consent', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: CampusAiScreen()));
    await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Referensi online'));
    await tester.pumpAndSettle();
    expect(find.text('Gunakan referensi online?'), findsOneWidget);
    await tester.tap(find.text('Setuju'));
    await tester.pumpAndSettle();
    expect(find.text('Cari sumber suatu topik...'), findsOneWidget);
    expect(
      tester
          .widget<TextButton>(
        find
            .ancestor(
          of: find.text('Lampiran'),
          matching: find.byWidgetPredicate((w) => w is TextButton),
        )
            .first,
      )
          .onPressed,
      isNotNull,
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
