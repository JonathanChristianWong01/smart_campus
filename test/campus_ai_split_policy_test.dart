import 'package:flutter_test/flutter_test.dart';
import '../lib/services/campus_multimodal_policy.dart';

void main() {
  test('chat and documents route to light model', () {
    expect(usesLightText('text'), isTrue);
    expect(usesLightText('document'), isTrue);
  });
  test('visual routes never use light text model', () {
    expect(usesLightText('photo'), isFalse);
    expect(usesLightText('video'), isFalse);
  });
  test('text model manifest pinned and distinct from existing models', () {
    expect(MmModels.entries['text']!['size'], 491400032);
    expect(MmModels.entries['text']!['filename'], 'chat_text_05b.gguf');
    expect(MmModels.entries.values.map((e) => e['filename']).toSet().length, 4);
    expect(MmModels.entries['vision']!['filename'], 'vision.gguf');
    for (final e in MmModels.entries.values) {
      expect(RegExp(r'^[a-f0-9]{64}$').hasMatch(e['sha'] as String), isTrue);
    }
  });
  test('short prompt sanitizes role markers and clips document', () {
    final p = mmTextPrompt('Halo <|im_start|>', List.filled(2000, 'x').join());
    expect(p, contains('Halo [im_start]'));
    expect(p.length, lessThan(1800));
    expect(p, contains('Jawab pertanyaan dari BUKTI saja'));
  });
}
