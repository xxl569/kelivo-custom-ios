import 'package:Kelivo/core/models/assistant.dart';
import 'package:Kelivo/core/services/tts/network_tts.dart';
import 'package:Kelivo/core/services/tts/tts_text_chunker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TtsTextChunker', () {
    test('splits long text on sentence boundaries', () {
      final chunks = TtsTextChunker.split(
        '第一句很短。第二句也不长！Third sentence is readable. '
        'Fourth sentence should start a new chunk.',
        maxChunkLength: 32,
      );

      expect(chunks, hasLength(greaterThan(1)));
      expect(chunks.every((chunk) => chunk.text.length <= 32), isTrue);
      expect(chunks.first.text, '第一句很短。第二句也不长！');
      expect(chunks.first.startOffset, 0);
      expect(chunks[1].startOffset, chunks.first.text.length);
    });

    test('hard-splits unpunctuated text without dropping characters', () {
      final source = List.filled(95, 'a').join();
      final chunks = TtsTextChunker.split(source, maxChunkLength: 30);

      expect(chunks.map((chunk) => chunk.text).join(), source);
      expect(chunks.map((chunk) => chunk.text.length), [30, 30, 30, 5]);
      expect(chunks.last.startOffset, 90);
    });

    test('punctuation and Unicode remain exact across normalized chunks', () {
      const text = '-3.14 https://example.invalid 1,000.5 😀🧪 end.';
      for (final limit in [4, 12, 220]) {
        final chunks = TtsTextChunker.split(text, maxChunkLength: limit);
        expect(chunks.map((c) => c.text).join(), text);
        expect(chunks.every((c) => c.text.length <= limit), isTrue);
        for (final chunk in chunks) {
          expect(String.fromCharCodes(chunk.text.runes), chunk.text);
          expect(
            chunk.text.codeUnits.first,
            isNot(inInclusiveRange(0xdc00, 0xdfff)),
          );
          expect(
            chunk.text.codeUnits.last,
            isNot(inInclusiveRange(0xd800, 0xdbff)),
          );
        }
        expect(chunks.last.endOffset, text.length);
      }
    });

    test('returns no chunks for blank input', () {
      expect(TtsTextChunker.split('   \n\n  '), isEmpty);
    });

    test('supports smaller firstChunkMaxLength for low-latency first playback', () {
      final source =
          '第一句很短。第二句也不长！第三句稍微长一点用来测试后续分块。第四句会继续合并在第二块里。';
      final chunks = TtsTextChunker.split(
        source,
        maxChunkLength: 90,
        firstChunkMaxLength: 20,
      );

      expect(chunks, hasLength(greaterThan(1)));
      expect(chunks.first.text.length, lessThanOrEqualTo(20));
      expect(chunks.map((c) => c.text).join(), source);
      expect(chunks.last.endOffset, source.length);
    });
  });

  group('Custom Assistant TTS voice binding & cloud auto-wake', () {
    test('Assistant serializes, deserializes and clears ttsVoice cleanly', () {
      const a = Assistant(id: 'a1', name: '久远', ttsVoice: 'kuon');
      final json = a.toJson();
      expect(json['ttsVoice'], 'kuon');

      final restored = Assistant.fromJson(json);
      expect(restored.ttsVoice, 'kuon');

      final cleared = restored.copyWith(clearTtsVoice: true);
      expect(cleared.ttsVoice, isNull);

      final legacy = Assistant.fromJson({'id': 'a2', 'name': '旧助手'});
      expect(legacy.ttsVoice, isNull);
    });

    test('applyTtsVoiceOverride replaces OpenAI voice while preserving wakeUrl', () {
      final base = OpenAiTtsOptions(
        id: 'svc1',
        enabled: true,
        name: 'Yinse Cloud',
        apiKey: 'sk-test',
        baseUrl: 'https://tts.200203071.xyz/v1',
        model: 'tts-1',
        voice: 'kuon',
        wakeUrl: 'https://example.com/wake',
      );

      final unchanged = applyTtsVoiceOverride(base, '  ');
      expect(identical(unchanged, base), isTrue);

      final overridden =
          applyTtsVoiceOverride(base, 'firefly') as OpenAiTtsOptions;
      expect(overridden.voice, 'firefly');
      expect(overridden.wakeUrl, 'https://example.com/wake');
      expect(overridden.baseUrl, base.baseUrl);
    });

    test('OpenAiTtsOptions wakeUrl round-trip and auto-derivation for Yinse host', () {
      final explicit = OpenAiTtsOptions(
        enabled: true,
        name: 'Custom',
        apiKey: 'sk-abc',
        baseUrl: 'https://custom.local/v1',
        model: 'tts-1',
        voice: 'kuon',
        wakeUrl: 'https://ctrl.local/start?key=1',
      );
      final parsed =
          TtsServiceOptions.fromJson(explicit.toJson()) as OpenAiTtsOptions;
      expect(parsed.wakeUrl, 'https://ctrl.local/start?key=1');
      expect(
        NetworkTtsService.resolveOpenAiWakeUrl(parsed),
        'https://ctrl.local/start?key=1',
      );

      final autoYinse = OpenAiTtsOptions(
        enabled: true,
        name: 'Yinse',
        apiKey: 'sk-yinse-123',
        baseUrl: 'https://tts.200203071.xyz/v1',
        model: 'tts-1',
        voice: 'kuon',
      );
      expect(
        NetworkTtsService.resolveOpenAiWakeUrl(autoYinse),
        'https://tts-ctrl.200203071.xyz/start?key=sk-yinse-123&format=text',
      );
    });
  });
}
