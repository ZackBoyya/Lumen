/// A single time-synced lyric line.
class LyricLine {
  const LyricLine({
    required this.timestamp,
    required this.text,
  });

  final Duration timestamp;
  final String text;
}

/// Parses standard LRC format (`[mm:ss.xx] Lyric text`) into sorted [LyricLine]s.
class LrcParser {
  LrcParser._();

  static final RegExp _timestampRegex = RegExp(r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]');

  static List<LyricLine> parse(String rawLrc) {
    final lines = <LyricLine>[];
    for (final rawLine in rawLrc.split('\n')) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty) continue;

      final matches = _timestampRegex.allMatches(trimmed).toList();
      if (matches.isEmpty) continue;

      final text = trimmed.replaceAll(_timestampRegex, '').trim();
      if (text.isEmpty) continue;

      for (final match in matches) {
        final minutes = int.tryParse(match.group(1) ?? '0') ?? 0;
        final seconds = int.tryParse(match.group(2) ?? '0') ?? 0;
        final fracStr = match.group(3) ?? '0';
        final millis = switch (fracStr.length) {
          1 => (int.tryParse(fracStr) ?? 0) * 100,
          2 => (int.tryParse(fracStr) ?? 0) * 10,
          _ => int.tryParse(fracStr.substring(0, 3)) ?? 0,
        };

        lines.add(
          LyricLine(
            timestamp: Duration(
              minutes: minutes,
              seconds: seconds,
              milliseconds: millis,
            ),
            text: text,
          ),
        );
      }
    }

    lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return lines;
  }
}
