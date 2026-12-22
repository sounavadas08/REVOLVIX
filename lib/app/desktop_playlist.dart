import 'dart:convert';

import 'package:path/path.dart' as path;

import '../features/library/local_library.dart';

/// Playlist entries can only reference audio already in the user's library.
({String name, List<LocalTrack> tracks, int skipped}) parseDesktopPlaylist(
  String filename,
  String raw,
  List<LocalTrack> library,
) {
  var name = path.basenameWithoutExtension(filename);
  final entries = <String>[];
  if (filename.toLowerCase().endsWith('.json')) {
    final data = jsonDecode(raw);
    if (data is Map && data['name'] is String) name = data['name'];
    final rows = data is Map ? data['tracks'] ?? data['trackIds'] : data;
    if (rows is! List) throw const FormatException();
    for (final row in rows) {
      if (row is String) entries.add(row);
      if (row is Map) {
        entries.add(
          (row['path'] ?? row['id'] ?? row['title'] ?? '').toString(),
        );
      }
    }
  } else {
    for (final text in const LineSplitter().convert(raw)) {
      final line = text.trim();
      if (line.startsWith('#PLAYLIST:')) name = line.substring(10).trim();
      if (line.isNotEmpty && !line.startsWith('#')) entries.add(line);
    }
  }
  final lookup = <String, LocalTrack?>{};
  for (final track in library) {
    for (final key in [
      track.id,
      track.path,
      path.basename(track.path),
      track.title,
      '${track.title}.${track.formatLabel}',
      '${track.artist} - ${track.title}.${track.formatLabel}',
    ]) {
      if (key.isEmpty) continue;
      lookup.update(
        key.toLowerCase(),
        (old) => old == track ? track : null,
        ifAbsent: () => track,
      );
    }
  }
  final matches = <LocalTrack>{};
  for (final entry in entries) {
    final key = entry.toLowerCase();
    final track = lookup[key] ?? lookup[path.basename(key)];
    if (track != null) matches.add(track);
  }
  return (
    name: name.trim().isEmpty ? 'Imported Playlist' : name.trim(),
    tracks: matches.toList(),
    skipped: entries.length - matches.length,
  );
}
