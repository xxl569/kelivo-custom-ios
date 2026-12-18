class TtsTextChunk {
  const TtsTextChunk({
    required this.index,
    required this.text,
    required this.startOffset,
  });

  final int index;
  final String text;
  final int startOffset;

  int get endOffset => startOffset + text.length;
}

class TtsTextChunker {
  const TtsTextChunker._();

  static List<TtsTextChunk> split(
    String text, {
    int maxChunkLength = 220,
    int? firstChunkMaxLength,
  }) {
    final normalized = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.isEmpty) return const <TtsTextChunk>[];

    if (maxChunkLength < 2) {
      throw RangeError.range(maxChunkLength, 2, null, 'maxChunkLength');
    }
    final safeMax = maxChunkLength;
    final firstMax = firstChunkMaxLength == null
        ? safeMax
        : firstChunkMaxLength.clamp(2, safeMax).toInt();
    final segments = _splitIntoSegments(
      normalized,
      safeMax,
      firstSegmentMaxLength: firstMax,
    );
    final chunks = <String>[];

    for (final segment in segments) {
      if (chunks.isEmpty) {
        chunks.add(segment);
        continue;
      }
      final currentLimit = chunks.length == 1 ? firstMax : safeMax;
      final merged = chunks.last + segment;
      if (merged.length <= currentLimit) {
        chunks[chunks.length - 1] = merged;
      } else {
        chunks.add(segment);
      }
    }

    var offset = 0;
    final result = <TtsTextChunk>[];
    for (var i = 0; i < chunks.length; i++) {
      final value = chunks[i];
      result.add(TtsTextChunk(index: i, text: value, startOffset: offset));
      offset += value.length;
    }
    return result;
  }

  static List<String> _splitIntoSegments(
    String text,
    int maxChunkLength, {
    int? firstSegmentMaxLength,
  }) {
    final segments = <String>[];
    final buffer = StringBuffer();

    void flush() {
      final value = buffer.toString();
      buffer.clear();
      if (value.isEmpty) return;
      segments.add(value);
    }

    for (final rune in text.runes) {
      final char = String.fromCharCode(rune);
      final limit =
          segments.isEmpty && firstSegmentMaxLength != null
          ? firstSegmentMaxLength
          : maxChunkLength;
      if (buffer.length + char.length > limit) flush();
      buffer.write(char);
      final activeLimit =
          segments.isEmpty && firstSegmentMaxLength != null
          ? firstSegmentMaxLength
          : maxChunkLength;
      if (_isSentenceBoundary(char) || buffer.length >= activeLimit) flush();
    }
    flush();
    return segments;
  }

  static bool _isSentenceBoundary(String char) {
    return const {'。', '！', '？', '；', '!', '?', ';', '.', '\n'}.contains(char);
  }
}
