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
    int? secondChunkMaxLength,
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
    final secondMax = secondChunkMaxLength == null
        ? safeMax
        : secondChunkMaxLength.clamp(2, safeMax).toInt();
    final segments = _splitIntoSegments(
      normalized,
      safeMax,
      firstSegmentMaxLength: firstMax,
    );
    final chunks = <String>[];

    void appendPiece(String piece) {
      if (piece.isEmpty) return;
      if (chunks.isEmpty) {
        chunks.add(piece);
        return;
      }
      final currentLimit = chunks.length == 1
          ? firstMax
          : (chunks.length == 2 ? secondMax : safeMax);
      final merged = chunks.last + piece;
      if (merged.length <= currentLimit) {
        chunks[chunks.length - 1] = merged;
        return;
      }
      final nextLimit = chunks.length == 1 ? secondMax : safeMax;
      if (piece.length > nextLimit) {
        final parts = _splitOversizedSegment(piece, nextLimit);
        chunks.add(parts.first);
        for (var i = 1; i < parts.length; i++) {
          appendPiece(parts[i]);
        }
      } else {
        chunks.add(piece);
      }
    }

    for (final segment in segments) {
      appendPiece(segment);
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

  static List<String> _splitOversizedSegment(String segment, int limit) {
    final out = <String>[];
    var rest = segment;
    while (rest.length > limit) {
      final candidate = rest.substring(0, limit);
      final splitAt = _findSoftBreakIndex(candidate, limit);
      if (splitAt != null && splitAt > 0 && splitAt < rest.length) {
        out.add(rest.substring(0, splitAt));
        rest = rest.substring(splitAt);
      } else {
        // 避免在 UTF-16 代理对中间硬切
        var cut = limit;
        if (cut > 1 &&
            rest.codeUnitAt(cut - 1) >= 0xd800 &&
            rest.codeUnitAt(cut - 1) <= 0xdbff) {
          cut -= 1;
        }
        out.add(rest.substring(0, cut));
        rest = rest.substring(cut);
      }
    }
    if (rest.isNotEmpty) out.add(rest);
    return out;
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

    // 超长无句末标点时优先回退至最近的逗号/顿号/冒号/省略号，避免在词语中间硬截断
    void flushWithSoftFallback(int limit) {
      final value = buffer.toString();
      if (value.isEmpty) return;
      final splitAt = _findSoftBreakIndex(value, limit);
      if (splitAt != null && splitAt > 0 && splitAt < value.length) {
        segments.add(value.substring(0, splitAt));
        buffer
          ..clear()
          ..write(value.substring(splitAt));
        return;
      }
      flush();
    }

    for (final rune in text.runes) {
      final char = String.fromCharCode(rune);
      final limit =
          segments.isEmpty && firstSegmentMaxLength != null
          ? firstSegmentMaxLength
          : maxChunkLength;
      if (buffer.length + char.length > limit) {
        flushWithSoftFallback(limit);
        if (buffer.length + char.length > limit) flush();
      }
      buffer.write(char);
      final activeLimit =
          segments.isEmpty && firstSegmentMaxLength != null
          ? firstSegmentMaxLength
          : maxChunkLength;
      if (_isSentenceBoundary(char)) {
        flush();
      } else if (buffer.length >= activeLimit) {
        flushWithSoftFallback(activeLimit);
      }
    }
    flush();
    return segments;
  }

  static int? _findSoftBreakIndex(String value, int limit) {
    final minPrefix = (limit * 0.35).floor().clamp(1, limit);
    // 第一优先：中文/英文标点软边界（跳过数字千分位逗号与时间冒号）
    for (var i = value.length - 1; i >= minPrefix - 1; i--) {
      final ch = value[i];
      if (!_isSoftBoundary(ch)) continue;
      if ((ch == ',' || ch == ':') &&
          i > 0 &&
          i + 1 < value.length &&
          _isAsciiDigit(value.codeUnitAt(i - 1)) &&
          _isAsciiDigit(value.codeUnitAt(i + 1))) {
        continue;
      }
      return i + 1;
    }
    // 第二优先：纯英文或带空格长句无标点时，退回最后一个空格边界避免硬劈单词
    for (var i = value.length - 1; i >= minPrefix - 1; i--) {
      if (value[i] == ' ') {
        return i + 1;
      }
    }
    return null;
  }

  static bool _isAsciiDigit(int unit) => unit >= 0x30 && unit <= 0x39;

  static bool _isSoftBoundary(String char) {
    return const {'，', '、', ',', '：', ':', '…'}.contains(char);
  }

  static bool _isSentenceBoundary(String char) {
    return const {'。', '！', '？', '；', '!', '?', ';', '.', '\n'}.contains(char);
  }
}
