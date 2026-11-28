import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/services/campus_multimodal_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const visual = MethodChannel('campus_vision');
  final calls = <MethodCall>[];
  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(visual, (c) async {
      calls.add(c);
      return null;
    });
  });
  tearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(visual, null),
  );
  test('speak passes text to Android; stop is separate', () async {
    final s = CampusMultimodalService();
    await s.speak('Indonesia merdeka pada 17 Agustus 1945.');
    await s.stopSpeaking();
    expect(calls.map((e) => e.method), ['ttsSpeak', 'ttsStop']);
    expect((calls.first.arguments as Map)['text'], contains('1945'));
    s.detach();
  });
  test('TTS error is propagated; no false success', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(visual, (c) async {
      throw PlatformException(
        code: 'TTS',
        message: 'Suara offline belum tersedia',
      );
    });
    final s = CampusMultimodalService();
    await expectLater(s.speak('Halo'), throwsA(isA<PlatformException>()));
    s.detach();
  });
  test('unknown import kind rejected before filesystem changes', () async {
    final s = CampusMultimodalService();
    await expectLater(s.importModel('unknown', 'missing'), throwsException);
    s.detach();
  });
  test('cancel dispatches immediately to visual channel', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('campus_speech'),
          (c) async => null,
    );
    final s = CampusMultimodalService();
    await s.cancel();
    expect(calls.single.method, 'cancel');
    s.detach();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('campus_speech'), null);
  });
}
