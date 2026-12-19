import 'package:flutter_test/flutter_test.dart';
import 'package:revolvix/features/lyrics/lyrics_service.dart';

void main() {
  test('lookup accepts plain lyrics and unknown playback duration', () {
    final result = selectLyricsResults([
      {'duration': 220, 'syncedLyrics': '', 'plainLyrics': 'Actual lyric line'},
    ], Duration.zero);
    expect(result?.isSynced, false);
    expect(result?.lines.single.text, 'Actual lyric line');
  });
  test('lookup rejects a different recording duration', () {
    expect(
      selectLyricsResults([
        {'duration': 300, 'syncedLyrics': '[00:01.00] Different version'},
      ], const Duration(seconds: 180)),
      isNull,
    );
  });

  test('matches song metadata instead of a video channel', () {
    final result = lyricQuery(
      'Atif Aslam - Dil Diyan Gallan (Lyrics) Tiger',
      'NH Soul Tune',
    );
    expect(result.title, 'Dil Diyan Gallan');
    expect(result.artist, 'Atif Aslam');
  });

  test('parses synced LRC timestamps, multi-tag lines, and offset', () {
    const raw = '''
[ar:REVOLVIX QA]
[ti:Amber]
[offset:500]
[00:01.00]First line
[00:03.50][00:10.00]Chorus line
''';

    final parsed = parseLyrics(raw);
    expect(parsed, isNotNull);
    expect(parsed!.isSynced, isTrue);
    expect(parsed.lines, hasLength(3));
    expect(parsed.lines[0].timestamp, const Duration(milliseconds: 500));
    expect(parsed.lines[0].text, 'First line');
    expect(parsed.lines[1].timestamp, const Duration(milliseconds: 3000));
    expect(parsed.lines[1].text, 'Chorus line');
    expect(parsed.lines[2].timestamp, const Duration(milliseconds: 9500));
    expect(parsed.lines[2].text, 'Chorus line');

    expect(
      activeLyricIndex(parsed.lines, const Duration(milliseconds: 400)),
      -1,
    );
    expect(
      activeLyricIndex(parsed.lines, const Duration(milliseconds: 3000)),
      1,
    );
    expect(activeLyricIndex(parsed.lines, const Duration(seconds: 12)), 2);
  });

  test('falls back to plain lyrics when no LRC timestamps exist', () {
    final parsed = parseLyrics('Line one\n\nLine two');
    expect(parsed, isNotNull);
    expect(parsed!.isSynced, isFalse);
    expect(parsed.lines.map((l) => l.text).toList(), ['Line one', 'Line two']);
    expect(parsed.lines.every((l) => l.timestamp == null), isTrue);
  });
}
