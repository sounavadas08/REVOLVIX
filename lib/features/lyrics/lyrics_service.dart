import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../library/local_library.dart';

class LyricsLine {
  const LyricsLine({required this.timestamp, required this.text});

  final Duration? timestamp;
  final String text;
}

class TrackLyrics {
  const TrackLyrics({
    required this.lines,
    required this.isSynced,
    required this.sourceLabel,
  });

  final List<LyricsLine> lines;
  final bool isSynced;
  final String sourceLabel;

  String toRawText() => lines
      .map((line) {
        final ts = line.timestamp;
        if (ts == null) return line.text;
        final mins = ts.inMinutes.toString().padLeft(2, '0');
        final secs = (ts.inSeconds % 60).toString().padLeft(2, '0');
        final centis = ((ts.inMilliseconds % 1000) ~/ 10).toString().padLeft(
          2,
          '0',
        );
        return '[$mins:$secs.$centis] ${line.text}';
      })
      .join('\n');
}

final _lrcTagPattern = RegExp(r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]');
final _lrcMetaPattern = RegExp(r'^\[[a-zA-Z]+:.*\]$');
final _lrcOffsetPattern = RegExp(
  r'^\[offset:([+-]?\d+)\]$',
  caseSensitive: false,
);

TrackLyrics? parseLyrics(String raw, {String sourceLabel = 'Lyrics'}) {
  final normalized = raw.replaceAll('\r\n', '\n').trim();
  if (normalized.isEmpty) return null;

  var offsetMs = 0;
  final synced = <LyricsLine>[];
  final plain = <LyricsLine>[];

  for (final rawLine in normalized.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;

    final offsetMatch = _lrcOffsetPattern.firstMatch(line);
    if (offsetMatch != null) {
      offsetMs = int.tryParse(offsetMatch.group(1) ?? '') ?? 0;
      continue;
    }

    final matches = _lrcTagPattern.allMatches(line).toList();
    if (matches.isNotEmpty) {
      final lyricText = line.replaceAll(_lrcTagPattern, '').trim();
      for (final match in matches) {
        final minutes = int.tryParse(match.group(1) ?? '') ?? 0;
        final seconds = int.tryParse(match.group(2) ?? '') ?? 0;
        final fracRaw = match.group(3) ?? '';
        final millis = switch (fracRaw.length) {
          0 => 0,
          1 => (int.tryParse(fracRaw) ?? 0) * 100,
          2 => (int.tryParse(fracRaw) ?? 0) * 10,
          _ => int.tryParse(fracRaw.substring(0, 3)) ?? 0,
        };
        final totalMs = (minutes * 60 + seconds) * 1000 + millis - offsetMs;
        synced.add(
          LyricsLine(
            timestamp: Duration(milliseconds: totalMs < 0 ? 0 : totalMs),
            text: lyricText.isEmpty ? '♪' : lyricText,
          ),
        );
      }
      continue;
    }

    if (_lrcMetaPattern.hasMatch(line)) continue;
    plain.add(LyricsLine(timestamp: null, text: line));
  }

  if (synced.isNotEmpty) {
    synced.sort((a, b) => a.timestamp!.compareTo(b.timestamp!));
    return TrackLyrics(
      lines: List.unmodifiable(synced),
      isSynced: true,
      sourceLabel: sourceLabel,
    );
  }
  if (plain.isEmpty) return null;
  return TrackLyrics(
    lines: List.unmodifiable(plain),
    isSynced: false,
    sourceLabel: sourceLabel,
  );
}

int activeLyricIndex(List<LyricsLine> lines, Duration position) {
  if (lines.isEmpty) return -1;
  var active = -1;
  for (var i = 0; i < lines.length; i++) {
    final ts = lines[i].timestamp;
    if (ts == null) continue;
    if (position >= ts) {
      active = i;
    } else {
      break;
    }
  }
  return active;
}

Future<TrackLyrics?> loadLyricsForTrack({
  required LocalLibrary library,
  LocalTrack? localTrack,
  String? activeId,
}) async {
  final trackId = localTrack?.id ?? activeId;
  if (trackId != null) {
    final saved = library.readSavedLyrics(trackId);
    if (saved != null) {
      final parsed = parseLyrics(saved, sourceLabel: 'Saved lyrics');
      if (parsed != null) return parsed;
    }
  }

  if (localTrack != null) {
    final base = p.withoutExtension(localTrack.path);
    for (final ext in const ['.lrc', '.txt']) {
      final sidecar = File('$base$ext');
      if (await sidecar.exists()) {
        final raw = await sidecar.readAsString();
        final parsed = parseLyrics(
          raw,
          sourceLabel: ext == '.lrc' ? 'Local LRC' : 'Sidecar text',
        );
        if (parsed != null) return parsed;
      }
    }
  }
  return null;
}

({String title, String artist}) lyricQuery(String title, String artist) {
  final parts = title.split(RegExp(r'\s+[-\u2013\u2014]\s+'));
  if (parts.length > 1) {
    artist = parts.first;
    title = parts[1];
  }
  return (
    title: title.split(RegExp(r'[|(\[]')).first.trim(),
    artist: artist
        .replaceFirst(RegExp(r' - Topic$', caseSensitive: false), '')
        .trim(),
  );
}

Future<TrackLyrics?> lookupTimedLyrics(
  String title,
  String artist,
  Duration? duration,
) async {
  final query = lyricQuery(title, artist);
  if (query.title.isEmpty) return null;
  final client = HttpClient()..userAgent = 'REVOLVIX/0.1';
  try {
    final uri = Uri.https('lrclib.net', '/api/search', {
      'track_name': query.title,
      if (query.artist.isNotEmpty) 'artist_name': query.artist,
    });
    final request = await client
        .getUrl(uri)
        .timeout(const Duration(seconds: 5));
    final response = await request.close().timeout(const Duration(seconds: 6));
    if (response.statusCode != 200) return null;
    final data = jsonDecode(
      await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 5)),
    );
    if (data is! List) return null;
    return selectLyricsResults(data, duration);
  } finally {
    client.close(force: true);
  }
}

TrackLyrics? selectLyricsResults(List data, Duration? duration) {
  TrackLyrics? best;
  var closest = double.infinity;
  for (final entry in data.whereType<Map>()) {
    final raw =
        entry['syncedLyrics'] is String &&
            (entry['syncedLyrics'] as String).trim().isNotEmpty
        ? entry['syncedLyrics']
        : entry['plainLyrics'];
    if (raw is! String || entry['duration'] is! num) continue;
    final difference = duration == null || duration == Duration.zero
        ? 0.0
        : ((entry['duration'] as num) - duration.inSeconds).abs().toDouble();
    if (difference > 12 || difference >= closest) continue;
    final parsed = parseLyrics(raw, sourceLabel: 'LRCLIB');
    if (parsed != null) {
      best = parsed;
      closest = difference;
    }
  }
  return best;
}
