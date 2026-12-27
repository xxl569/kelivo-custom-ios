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

  group('Custom Assistant TTS voice binding & cloud chunk alignment', () {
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

    test('applyTtsVoiceOverride replaces OpenAI voice cleanly', () {
      final base = OpenAiTtsOptions(
        id: 'svc1',
        enabled: true,
        name: 'Yinse Cloud',
        apiKey: 'sk-test',
        baseUrl: 'https://tts.200203071.xyz/v1',
        model: 'tts-1',
        voice: 'kuon',
      );

      final unchanged = applyTtsVoiceOverride(base, '  ');
      expect(identical(unchanged, base), isTrue);

      final overridden =
          applyTtsVoiceOverride(base, 'firefly') as OpenAiTtsOptions;
      expect(overridden.voice, 'firefly');
      expect(overridden.baseUrl, base.baseUrl);
      expect(networkTtsMaxCharsPerRequest(base), 70);
      expect(networkTtsFirstChunkMaxChars(base), 42);
      expect(networkTtsSecondChunkMaxChars(base), 44);
      expect(networkTtsPrefetchCount(base), 4);
    });

    test('supports progressive 42 -> 44 -> 70 chunking including oversized second sentence', () {
      const source =
          '第一段刚好控制在四十来字以内，确保首句能够极快出声。'
          '第二段是一个故意写得很长的超长句子，中间带着逗号停顿，测试超过四十四字时能按逗号优雅拆分而不是硬生生截断词语。'
          '第三段和第四段则可以放宽到七十字以内合并，提升后续蓄水池稳态吞吐效率。';
      final chunks = TtsTextChunker.split(
        source,
        maxChunkLength: 70,
        firstChunkMaxLength: 42,
        secondChunkMaxLength: 44,
      );

      expect(chunks, hasLength(greaterThanOrEqualTo(3)));
      expect(chunks[0].text.length, lessThanOrEqualTo(42));
      expect(chunks[1].text.length, lessThanOrEqualTo(44));
      expect(chunks.every((c) => c.text.length <= 70), isTrue);
      expect(chunks.map((c) => c.text).join(), source);
      expect(chunks.last.endOffset, source.length);
    });

    test('falls back to comma boundaries on long unended clauses without splitting words', () {
      const source =
          '虽然今天傍晚的风有点凉，但是走在河边散步还是很舒服，而且远处的夕阳把整片天空都染成了漂亮的橘红色，让人忍不住想多停留一会儿';
      final chunks = TtsTextChunker.split(source, maxChunkLength: 36);

      expect(chunks, hasLength(greaterThan(1)));
      expect(chunks.map((c) => c.text).join(), source);
      expect(chunks.every((c) => c.text.length <= 36), isTrue);
      expect(chunks.first.text.endsWith('，'), isTrue);
    });

    test('does not break inside numeric thousands commas like 1,000', () {
      const source = '本次测试总共统计了1,000条样本，并且每一条都核验通过了。';
      final chunks = TtsTextChunker.split(source, maxChunkLength: 20);

      expect(chunks.map((c) => c.text).join(), source);
      expect(chunks.any((c) => c.text.contains('1,000')), isTrue);
    });

    test('falls back to whitespace on long unpunctuated English text without splitting words', () {
      const source =
          'internationalization compatibility architecture verification pipeline completes cleanly';
      final chunks = TtsTextChunker.split(source, maxChunkLength: 36);

      expect(chunks, hasLength(greaterThan(1)));
      expect(chunks.map((c) => c.text).join(), source);
      expect(chunks.every((c) => c.text.length <= 36), isTrue);
      expect(chunks.first.text.endsWith(' '), isTrue);
    });
  });
}
