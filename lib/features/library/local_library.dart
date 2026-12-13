import 'dart:io';
import 'dart:isolate';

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
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  final String path;
  final String? coverPath;
  final Duration? duration;
  final bool liked;

  String get detail =>
      [artist, album].where((tag) => tag.isNotEmpty).join(' · ');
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
      final version = db.select('PRAGMA user_version').single.values.single;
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
            liked INTEGER NOT NULL DEFAULT 0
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
          PRAGMA user_version = 1;
          COMMIT;
        ''');
      } else if (version != 1) {
        throw StateError('Unsupported library database version.');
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
    );
  }

  List<LocalTrack> tracks({String query = '', bool likedOnly = false}) {
    final trimmed = query.trim();
    final rows = _db.select(
      'SELECT * FROM tracks WHERE liked >= ? ORDER BY added_at DESC, title COLLATE NOCASE',
      [likedOnly ? 1 : 0],
    );
    final all = rows.map(_readTrack).toList(growable: false);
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

  Future<ImportResult> importFiles(Iterable<XFile> files) async {
    final audioDirectory = await Directory(p.join(root.path, 'audio')).create();
    var added = 0;
    var duplicates = 0;
    var failed = 0;
    for (final source in files) {
      try {
        if (await _importFile(source, audioDirectory)) {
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

  Future<bool> _importFile(XFile source, Directory directory) async {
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
      final cover = tags?.cover;
      final coverName = cover == null ? null : '$id.cover';
      if (coverName != null) {
        await File(p.join(stage.path, coverName))
            .writeAsBytes(cover!, flush: true);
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
            (id, title, artist, album, filename, cover, duration_ms, added_at)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?)
          ''',
          [
            id,
            _tag(tags?.title) ?? p.basenameWithoutExtension(source.name),
            _tag(tags?.artist) ?? '',
            _tag(tags?.album) ?? '',
            installedName,
            coverName,
            tags?.duration?.inMilliseconds,
            DateTime.now().millisecondsSinceEpoch,
          ],
        );
        _db.execute('COMMIT');
        return true;
      } catch (_) {
        _db.execute('ROLLBACK');
        rethrow;
      }
    } finally {
      await stage.delete(recursive: true);
    }
  }

  void close() => _db.close();
}

String? _tag(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

typedef _Tags = ({
  String? title,
  String? artist,
  String? album,
  Duration? duration,
  List<int>? cover,
});

_Tags? _readTags(String path) {
  try {
    final metadata = readMetadata(File(path), getImage: true);
    final covers = metadata.pictures.where(
      (picture) => picture.bytes.length <= 8 * 1024 * 1024,
    );
    return (
      title: metadata.title,
      artist: metadata.artist,
      album: metadata.album,
      duration: metadata.duration,
      cover: covers.firstOrNull?.bytes,
    );
  } catch (_) {
    return null;
  }
}
