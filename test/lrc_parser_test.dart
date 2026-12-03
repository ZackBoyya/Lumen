import 'package:flutter_test/flutter_test.dart';

import 'package:lumen/data/lyrics/lrc_parser.dart';

void main() {
  test('LrcParser parses synced timestamps and sorts chronologically', () {
    const raw = '''
[ti:Midnight Horizon]
[00:12.50]Floating past the midnight horizon line
[00:00.00]City lights dissolve into the velvet dark
[00:18.25][00:24.00]Every crystal echo falling right in time
''';

    final lines = LrcParser.parse(raw);
    expect(lines, hasLength(4));
    expect(lines[0].timestamp, equals(Duration.zero));
    expect(lines[0].text, equals('City lights dissolve into the velvet dark'));
    expect(
      lines[1].timestamp,
      equals(const Duration(seconds: 12, milliseconds: 500)),
    );
    expect(
      lines[2].timestamp,
      equals(const Duration(seconds: 18, milliseconds: 250)),
    );
    expect(lines[3].timestamp, equals(const Duration(seconds: 24)));
  });
}
