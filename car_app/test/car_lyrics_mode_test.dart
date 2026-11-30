import 'package:flutter_test/flutter_test.dart';
import 'package:my_yaris/ui/car_lyrics_mode_page.dart';

void main() {
  test('parseSyncedLyrics parses standard & multi-timestamp LRC with bilingual tlyric', () {
    const rawLrc = '''
[00:01.20]First line
[00:05.500][00:15.00]Chorus line
[00:10.05]Second line
''';
    const rawTlyric = '''
[00:01.25]第一行翻译
[00:05.52]副歌翻译
[00:15.00]副歌翻译
''';

    final lines = parseSyncedLyrics(rawLrc, rawTlyric: rawTlyric);
    expect(lines.length, 4);
    expect(lines[0].time, const Duration(seconds: 1, milliseconds: 200));
    expect(lines[0].text, 'First line');
    expect(lines[0].translation, '第一行翻译');

    expect(lines[1].time, const Duration(seconds: 5, milliseconds: 500));
    expect(lines[1].text, 'Chorus line');
    expect(lines[1].translation, '副歌翻译');

    expect(lines[2].time, const Duration(seconds: 10, milliseconds: 50));
    expect(lines[2].text, 'Second line');
    expect(lines[2].translation, isNull);

    expect(lines[3].time, const Duration(seconds: 15));
    expect(lines[3].text, 'Chorus line');
    expect(lines[3].translation, '副歌翻译');
  });
}
