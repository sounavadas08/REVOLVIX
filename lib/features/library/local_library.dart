import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../providers/recording_matcher.dart';

class LocalTrack {
  const LocalTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.path,
    required this.coverPath,
    required this.duration,
    required this.liked,
    this.genre,
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  final String path;
  final String? coverPath;
  final Duration? duration;
  final bool liked;
  final String? genre;

  String get detail =>
      [artist, album].where((tag) => tag.isNotEmpty).join(' · ');

  String get formatLabel {
    final ext = p.extension(path).replaceFirst('.', '').toUpperCase();
    return ext.isEmpty ? 'Audio' : ext;
  }
}

class LocalPlaylist {
  const LocalPlaylist({
    required this.id,
    required this.name,
    required this.trackCount,
    required this.coverPath,
    required this.createdAt,
  });

  final String id;
  final String name;
  final int trackCount;
  final String? coverPath;
  final int createdAt;
}

class LocalAlbum {
  const LocalAlbum({
    required this.name,
    required this.artist,
    required this.coverPath,
    required this.tracks,
  });

  final String name;
  final String artist;
  final String? coverPath;
  final List<LocalTrack> tracks;
}

class LocalArtist {
  const LocalArtist({
    required this.name,
    required this.coverPath,
    required this.tracks,
  });

  final String name;
  final String? coverPath;
  final List<LocalTrack> tracks;
}

typedef ImportResult = ({int added, int duplicates, int failed});
typedef ResumePoint = ({LocalTrack track, Duration position});

class LocalLibrary {
  LocalLibrary._(this.root, this._db);

  static const extensions = ['mp3', 'aac', 'flac', 'wav', 'ogg', 'opus', 'm4a'];
  final Directory root;
  final Database _db;

  static Future<LocalLibrary> open(Directory root) async {
    await root.create(recursive: true);
    final db = sqlite3.open(p.join(root.path, 'library.sqlite'));
    try {
      db.execute('PRAGMA foreign_keys = ON');
      db.execute('PRAGMA busy_timeout = 3000');
      db.execute('PRAGMA journal_mode = WAL');
      final version =
          db.select('PRAGMA user_version').single.values.single as int;
      if (version == 0) {
        db.execute('''
          BEGIN IMMEDIATE;
          CREATE TABLE IF NOT EXISTS tracks (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            artist TEXT NOT NULL,
            album TEXT NOT NULL,
            filename TEXT NOT NULL UNIQUE,
            cover TEXT,
            duration_ms INTEGER,
            added_at INTEGER NOT NULL,
            liked INTEGER NOT NULL DEFAULT 0,
            genre TEXT DEFAULT ''
          );
          CREATE TABLE IF NOT EXISTS settings (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          );
          CREATE TABLE IF NOT EXISTS playback (
            track_id TEXT PRIMARY KEY REFERENCES tracks(id) ON DELETE CASCADE,
            position_ms INTEGER NOT NULL,
            played_at INTEGER NOT NULL
          );
          CREATE INDEX IF NOT EXISTS playback_recent ON playback(played_at DESC);
          CREATE TABLE IF NOT EXISTS playlists (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            created_at INTEGER NOT NULL
          );
          CREATE TABLE IF NOT EXISTS playlist_tracks (
            playlist_id TEXT NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
            track_id TEXT NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
            position INTEGER NOT NULL,
            PRIMARY KEY (playlist_id, track_id)
          );
          CREATE INDEX IF NOT EXISTS playlist_tracks_order
            ON playlist_tracks(playlist_id, position);
          PRAGMA user_version = 2;
          COMMIT;
        ''');
      } else if (version == 1) {
        db.execute('''
          BEGIN IMMEDIATE;
          CREATE TABLE IF NOT EXISTS playlists (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            created_at INTEGER NOT NULL
          );
          CREATE TABLE IF NOT EXISTS playlist_tracks (
            playlist_id TEXT NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
            track_id TEXT NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
            position INTEGER NOT NULL,
            PRIMARY KEY (playlist_id, track_id)
          );
          CREATE INDEX IF NOT EXISTS playlist_tracks_order
            ON playlist_tracks(playlist_id, position);
          PRAGMA user_version = 2;
          COMMIT;
        ''');
      } else if (version != 2) {
        throw StateError('Unsupported library database version.');
      }
      if (!db
          .select('PRAGMA table_info(tracks)')
          .any((row) => row['name'] == 'genre')) {
        db.execute("ALTER TABLE tracks ADD COLUMN genre TEXT DEFAULT ''");
      }
      return LocalLibrary._(root, db);
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  LocalTrack _readTrack(Row row) {
    final cover = row['cover'] as String?;
    final milliseconds = row['duration_ms'] as int?;
    final genre = row['genre'] as String?;
    return LocalTrack(
      id: row['id'] as String,
      title: row['title'] as String,
      artist: row['artist'] as String,
      album: row['album'] as String,
      path: p.join(root.path, 'audio', row['filename'] as String),
      coverPath: cover == null ? null : p.join(root.path, 'audio', cover),
      duration: milliseconds == null
          ? null
          : Duration(milliseconds: milliseconds),
      liked: row['liked'] == 1,
      genre: (genre == null || genre.isEmpty) ? null : genre,
    );
  }

  List<LocalTrack> tracks({String query = '', bool likedOnly = false}) {
    final rows = _db.select(
      'SELECT * FROM tracks WHERE liked >= ? ORDER BY added_at DESC, title COLLATE NOCASE',
      [likedOnly ? 1 : 0],
    );
    final all = rows.map(_readTrack).toList(growable: false);
    return searchTracks(all, query);
  }

  static List<LocalTrack> searchTracks(List<LocalTrack> all, String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return all;

    final words = trimmed.toLowerCase().split(RegExp(r'\s+'));
    final scored = <({LocalTrack track, double score})>[];
    for (final track in all) {
      final labels = '${track.title} ${track.artist} ${track.album}'
          .toLowerCase();
      final exact = words.every(labels.contains);
      final score = scoreTrackQuery(
        trimmed,
        title: track.title,
        artist: track.artist,
        album: track.album,
      );
      if (exact || score >= 0.56) {
        scored.add((track: track, score: exact ? 1.0 + score : score));
      }
    }
    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.map((entry) => entry.track).toList(growable: false);
  }

  List<LocalAlbum> albums([List<LocalTrack>? snapshot]) {
    final byKey = <String, List<LocalTrack>>{};
    for (final track in snapshot ?? tracks()) {
      final albumName = track.album.trim();
      if (albumName.isEmpty) continue;
      final key = albumName.toLowerCase();
      byKey.putIfAbsent(key, () => []).add(track);
    }
    final result = byKey.values.map((group) {
      final first = group.first;
      final cover = group
          .map((t) => t.coverPath)
          .firstWhere((c) => c != null, orElse: () => null);
      final artists = group
          .map((t) => t.artist.trim())
          .where((a) => a.isNotEmpty)
          .toSet();
      final artistLabel = artists.isEmpty
          ? 'Unknown artist'
          : artists.length == 1
          ? artists.first
          : 'Various artists';
      return LocalAlbum(
        name: first.album.trim(),
        artist: artistLabel,
        coverPath: cover,
        tracks: List.unmodifiable(group),
      );
    }).toList();
    result.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return result;
  }

  List<LocalArtist> artists([List<LocalTrack>? snapshot]) {
    final byKey = <String, List<LocalTrack>>{};
    for (final track in snapshot ?? tracks()) {
      final artistName = track.artist.trim();
      if (artistName.isEmpty) continue;
      final key = artistName.toLowerCase();
      byKey.putIfAbsent(key, () => []).add(track);
    }
    final result = byKey.values.map((group) {
      final cover = group
          .map((t) => t.coverPath)
          .firstWhere((c) => c != null, orElse: () => null);
      return LocalArtist(
        name: group.first.artist.trim(),
        coverPath: cover,
        tracks: List.unmodifiable(group),
      );
    }).toList();
    result.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return result;
  }

  Map<String, List<LocalTrack>> genres([List<LocalTrack>? snapshot]) {
    final byKey = <String, List<LocalTrack>>{};
    for (final track in snapshot ?? tracks()) {
      final genre = (track.genre ?? '').trim();
      if (genre.isEmpty) continue;
      final key = genre.toLowerCase();
      byKey.putIfAbsent(key, () => []).add(track);
    }
    return byKey;
  }

  List<LocalPlaylist> playlists() {
    final rows = _db.select('''
      SELECT p.id, p.name, p.created_at,
             COUNT(pt.track_id) AS track_count,
             (SELECT t.cover FROM playlist_tracks pt2
              JOIN tracks t ON t.id = pt2.track_id
              WHERE pt2.playlist_id = p.id AND t.cover IS NOT NULL
              ORDER BY pt2.position LIMIT 1) AS cover
      FROM playlists p
      LEFT JOIN playlist_tracks pt ON pt.playlist_id = p.id
      GROUP BY p.id
      ORDER BY p.created_at DESC, p.name COLLATE NOCASE
    ''');
    return rows
        .map((row) {
          final cover = row['cover'] as String?;
          return LocalPlaylist(
            id: row['id'] as String,
            name: row['name'] as String,
            trackCount: row['track_count'] as int,
            coverPath: cover == null ? null : p.join(root.path, 'audio', cover),
            createdAt: row['created_at'] as int,
          );
        })
        .toList(growable: false);
  }

  LocalPlaylist createPlaylist(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Playlist name cannot be empty.');
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = 'pl-$now-${DateTime.now().microsecond}';
    _db.execute(
      'INSERT INTO playlists(id, name, created_at) VALUES (?, ?, ?)',
      [id, trimmed, now],
    );
    return LocalPlaylist(
      id: id,
      name: trimmed,
      trackCount: 0,
      coverPath: null,
      createdAt: now,
    );
  }

  void renamePlaylist(String id, String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    _db.execute('UPDATE playlists SET name = ? WHERE id = ?', [trimmed, id]);
  }

  void deletePlaylist(String id) {
    _db.execute('DELETE FROM playlists WHERE id = ?', [id]);
  }

  List<LocalTrack> playlistTracks(String playlistId) => _db
      .select(
        '''
        SELECT tracks.* FROM playlist_tracks
        JOIN tracks ON tracks.id = playlist_tracks.track_id
        WHERE playlist_tracks.playlist_id = ?
        ORDER BY playlist_tracks.position ASC
        ''',
        [playlistId],
      )
      .map(_readTrack)
      .toList(growable: false);

  void addTrackToPlaylist(String playlistId, String trackId) {
    final maxRow = _db.select(
      'SELECT COALESCE(MAX(position), -1) AS max_pos FROM playlist_tracks WHERE playlist_id = ?',
      [playlistId],
    );
    final nextPos = (maxRow.single['max_pos'] as int) + 1;
    _db.execute(
      '''
      INSERT OR IGNORE INTO playlist_tracks(playlist_id, track_id, position)
      VALUES (?, ?, ?)
      ''',
      [playlistId, trackId, nextPos],
    );
  }

  // Swap adjacent positions without assuming deletion has closed every gap.
  void movePlaylistTrack(String playlistId, int from, int to) {
    if ((from - to).abs() != 1 || from < 0 || to < 0) return;
    final rows = _db.select(
      'SELECT position FROM playlist_tracks WHERE playlist_id = ? ORDER BY position LIMIT 2 OFFSET ?',
      [playlistId, from < to ? from : to],
    );
    if (rows.length != 2) return;
    final a = rows.first['position'];
    final b = rows.last['position'];
    _db.execute(
      'UPDATE playlist_tracks SET position = CASE position WHEN ? THEN ? ELSE ? END WHERE playlist_id = ? AND position IN (?,?)',
      [a, b, a, playlistId, a, b],
    );
  }

  void removeTrackFromPlaylist(String playlistId, String trackId) {
    _db.execute(
      'DELETE FROM playlist_tracks WHERE playlist_id = ? AND track_id = ?',
      [playlistId, trackId],
    );
  }

  String _safeLyricsName(String trackId) =>
      trackId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

  String? readSavedLyrics(String trackId) {
    final safe = _safeLyricsName(trackId);
    for (final ext in const ['lrc', 'txt']) {
      final file = File(p.join(root.path, 'lyrics', '$safe.$ext'));
      if (file.existsSync()) {
        final content = file.readAsStringSync().trim();
        if (content.isNotEmpty) return content;
      }
    }
    return null;
  }

  void saveLyrics(String trackId, String content) {
    final trimmed = content.trim();
    final safe = _safeLyricsName(trackId);
    final dir = Directory(p.join(root.path, 'lyrics'))
      ..createSync(recursive: true);
    final lrc = File(p.join(dir.path, '$safe.lrc'));
    if (trimmed.isEmpty) {
      if (lrc.existsSync()) lrc.deleteSync();
      return;
    }
    lrc.writeAsStringSync(trimmed, flush: true);
  }

  List<LocalTrack> recentlyPlayed() => _db
      .select('''
        SELECT tracks.* FROM playback JOIN tracks ON tracks.id = playback.track_id
        ORDER BY playback.played_at DESC LIMIT 12
      ''')
      .map(_readTrack)
      .toList(growable: false);

  ResumePoint? resumePoint() {
    final rows = _db.select('''
      SELECT tracks.*, playback.position_ms FROM playback
      JOIN tracks ON tracks.id = playback.track_id
      ORDER BY playback.played_at DESC LIMIT 1
    ''');
    if (rows.isEmpty) return null;
    final row = rows.single;
    return (
      track: _readTrack(row),
      position: Duration(milliseconds: row['position_ms'] as int),
    );
  }

  void savePosition(String id, Duration position) => _db.execute(
    '''
    INSERT INTO playback(track_id, position_ms, played_at) VALUES (?, ?, ?)
    ON CONFLICT(track_id) DO UPDATE SET position_ms = excluded.position_ms,
      played_at = excluded.played_at
    ''',
    [id, position.inMilliseconds, DateTime.now().millisecondsSinceEpoch],
  );

  void setLiked(String id, bool liked) => _db.execute(
    'UPDATE tracks SET liked = ? WHERE id = ?',
    [liked ? 1 : 0, id],
  );

  String? setting(String key) {
    final rows = _db.select('SELECT value FROM settings WHERE key = ?', [key]);
    return rows.isEmpty ? null : rows.single['value'] as String;
  }

  void saveSetting(String key, String value) => _db.execute(
    '''
    INSERT INTO settings(key, value) VALUES (?, ?)
    ON CONFLICT(key) DO UPDATE SET value = excluded.value
    ''',
    [key, value],
  );

  Future<ImportResult> importFiles(
    Iterable<XFile> files, {
    String? title,
    String? artist,
    String? album,
    String? genre,
    Duration? duration,
    String? cover,
  }) async {
    final audioDirectory = await Directory(p.join(root.path, 'audio')).create();
    var added = 0;
    var duplicates = 0;
    var failed = 0;
    for (final source in files) {
      try {
        if (await _importFile(
          source,
          audioDirectory,
          title,
          artist,
          album,
          genre,
          duration,
          cover,
        )) {
          added++;
        } else {
          duplicates++;
        }
      } on Exception {
        failed++;
      }
    }
    return (added: added, duplicates: duplicates, failed: failed);
  }

  Future<bool> _importFile(
    XFile source,
    Directory directory,
    String? title,
    String? artist,
    String? album,
    String? genre,
    Duration? duration,
    String? cover,
  ) async {
    final extension = p
        .extension(source.name)
        .toLowerCase()
        .replaceFirst('.', '');
    if (!extensions.contains(extension)) {
      throw const FormatException('Unsupported file extension.');
    }
    final stage = await directory.createTemp('.import-');
    try {
      final staged = File(p.join(stage.path, 'audio.$extension'));
      await source.openRead().cast<List<int>>().pipe(staged.openWrite());
      if (await staged.length() == 0) {
        throw const FormatException('Empty audio file.');
      }
      final digest = await sha256.bind(staged.openRead()).first;
      final id = digest.toString();
      final stagedPath = staged.path;
      final tags = await Isolate.run(() => _readTags(stagedPath));
      final filename = '$id.$extension';
      // The download path passes a remote artwork URL; local imports rely on
      // embedded tags. Both end up written as raw bytes next to the audio.
      List<int>? coverBytes;
      if (cover != null) {
        coverBytes = await _downloadBytes(cover) ?? tags?.cover;
      } else {
        coverBytes = tags?.cover;
      }
      final coverName = coverBytes != null ? '$id.cover' : null;
      if (coverName != null) {
        await File(p.join(stage.path, coverName))
            .writeAsBytes(coverBytes!, flush: true);
      }

      _db.execute('BEGIN IMMEDIATE');
      try {
        final existing = _db.select(
          'SELECT filename FROM tracks WHERE id = ?',
          [id],
        );
        final installedName = existing.isEmpty
            ? filename
            : existing.single['filename'] as String;
        final installed = File(p.join(directory.path, installedName));
        if (existing.isNotEmpty && installed.existsSync()) {
          _db.execute('COMMIT');
          return false;
        }
        if (!installed.existsSync()) staged.renameSync(installed.path);
        if (coverName != null) {
          final installedCover = File(p.join(directory.path, coverName));
          if (!installedCover.existsSync()) {
            File(p.join(stage.path, coverName)).renameSync(installedCover.path);
          }
        }
        _db.execute(
          '''
          INSERT OR IGNORE INTO tracks
            (id, title, artist, album, filename, cover, duration_ms, added_at, genre)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
          ''',
          [
            id,
            _tag(tags?.title) ??
                _tag(title) ??
                p.basenameWithoutExtension(source.name),
            _tag(tags?.artist) ?? _tag(artist) ?? '',
            _tag(tags?.album) ?? _tag(album) ?? '',
            installedName,
            coverName,
            (tags?.duration ?? duration)?.inMilliseconds,
            DateTime.now().millisecondsSinceEpoch,
            _tag(tags?.genre) ?? _tag(genre) ?? '',
          ],
        );
        _db.execute('COMMIT');
        final embeddedLyrics = _tag(tags?.lyrics);
        if (embeddedLyrics != null && readSavedLyrics(id) == null) {
          saveLyrics(id, embeddedLyrics);
        }
        return true;
      } catch (_) {
        _db.execute('ROLLBACK');
        rethrow;
      }
    } finally {
      await stage.delete(recursive: true);
    }
  }

  Future<bool> repairArtwork(LocalTrack track, String? url) async {
    final bytes = await _downloadBytes(url);
    if (bytes == null) return false;
    try {
      final codec = await ui.instantiateImageCodec(Uint8List.fromList(bytes));
      codec.dispose();
      final name = '${track.id}.cover';
      await File(p.join(root.path, 'audio', name))
          .writeAsBytes(bytes, flush: true);
      _db.execute('UPDATE tracks SET cover = ? WHERE id = ?', [name, track.id]);
      return true;
    } on Exception {
      return false;
    }
  }

  void close() => _db.close();
}

String? _tag(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

Future<List<int>?> _downloadBytes(String? url) async {
  if (url == null) return null;
  const limit = 16 * 1024 * 1024;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final request = await client.getUrl(Uri.parse(url));
    final response = await request.close().timeout(const Duration(seconds: 10));
    if (response.statusCode != 200 || response.contentLength > limit) {
      return null;
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response) {
      builder.add(chunk);
      if (builder.length > limit) return null;
    }
    return builder.takeBytes();
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

typedef _Tags = ({
  String? genre,
  String? title,
  String? artist,
  String? album,
  Duration? duration,
  List<int>? cover,
  String? lyrics,
});

_Tags? _readTags(String path) {
  try {
    final metadata = readMetadata(File(path), getImage: true);
    final covers = metadata.pictures.where(
      (picture) => picture.bytes.length <= 8 * 1024 * 1024,
    );
    return (
      genre: metadata.genres.firstOrNull,
      title: metadata.title,
      artist: metadata.artist,
      album: metadata.album,
      duration: metadata.duration,
      cover: covers.firstOrNull?.bytes,
      lyrics: metadata.lyrics,
    );
  } catch (_) {
    return null;
  }
}
