import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'sync_models.dart';

class SyncCache {
  SyncCache._(this._db);

  final Database _db;

  static SyncCache open(Directory root) {
    final db = sqlite3.open(p.join(root.path, 'online.sqlite'));
    try {
      db.execute('PRAGMA busy_timeout = 3000');
      db.execute('PRAGMA journal_mode = WAL');
      db.execute('''
        CREATE TABLE IF NOT EXISTS cloud_accounts (
          owner TEXT PRIMARY KEY,
          device_id TEXT NOT NULL,
          cursor INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE IF NOT EXISTS cloud_state (
          owner TEXT NOT NULL,
          entity TEXT NOT NULL,
          revision INTEGER NOT NULL,
          data TEXT NOT NULL,
          PRIMARY KEY (owner, entity)
        );
        CREATE TABLE IF NOT EXISTS cloud_relinks (
          owner TEXT PRIMARY KEY,
          device_id TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS cloud_outbox (
          sequence INTEGER PRIMARY KEY AUTOINCREMENT,
          owner TEXT NOT NULL,
          entity TEXT NOT NULL,
          kind TEXT NOT NULL,
          id TEXT NOT NULL UNIQUE,
          base_revision INTEGER NOT NULL,
          data TEXT NOT NULL,
          attempted INTEGER NOT NULL DEFAULT 0
        );
        CREATE INDEX IF NOT EXISTS cloud_outbox_owner_sequence
          ON cloud_outbox(owner, sequence);
        CREATE INDEX IF NOT EXISTS cloud_outbox_owner_entity
          ON cloud_outbox(owner, entity, sequence);
      ''');
      return SyncCache._(db);
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  String deviceFor(String owner) {
    final known = _db.select(
      'SELECT device_id FROM cloud_accounts WHERE owner = ?',
      [owner],
    );
    if (known.isNotEmpty) return known.single['device_id'] as String;
    _db.execute(
      'INSERT OR IGNORE INTO cloud_accounts(owner, device_id) VALUES (?, ?)',
      [owner, newSyncId()],
    );
    return _db.select('SELECT device_id FROM cloud_accounts WHERE owner = ?', [
          owner,
        ]).single['device_id']
        as String;
  }

  int cursor(String owner) =>
      _db.select('SELECT cursor FROM cloud_accounts WHERE owner = ?', [
            owner,
          ]).single['cursor']
          as int;

  void replaceDevice(String owner, String deviceId) {
    _transaction(() {
      _db.execute('UPDATE cloud_accounts SET device_id = ? WHERE owner = ?', [
        deviceId,
        owner,
      ]);
      // An attempted mutation is bound to its original device. Never replay it under a new ID.
      _db.execute('DELETE FROM cloud_outbox WHERE owner = ?', [owner]);
      _db.execute('DELETE FROM cloud_relinks WHERE owner = ?', [owner]);
    });
  }

  String relinkCandidate(String owner) {
    _db.execute(
      'INSERT OR IGNORE INTO cloud_relinks(owner, device_id) VALUES (?, ?)',
      [owner, newSyncId()],
    );
    return _db.select('SELECT device_id FROM cloud_relinks WHERE owner = ?', [
          owner,
        ]).single['device_id']
        as String;
  }

  List<TrackMetadata> favorites(String owner) =>
      _db
          .select(
            '''
    SELECT data FROM cloud_state WHERE owner = ?
      AND entity LIKE 'favorite:%'
      AND NOT EXISTS (
        SELECT 1 FROM cloud_outbox
        WHERE cloud_outbox.owner = cloud_state.owner AND cloud_outbox.entity = cloud_state.entity
      )
    UNION ALL
    SELECT data FROM cloud_outbox AS queued WHERE owner = ? AND kind = 'favorite'
      AND NOT EXISTS (
        SELECT 1 FROM cloud_outbox AS newer
        WHERE newer.owner = queued.owner AND newer.entity = queued.entity AND newer.sequence > queued.sequence
      )
    ''',
            [owner, owner],
          )
          .map((row) => _decoded(row['data'] as String))
          .where((data) => data['liked'] == true)
          .map(TrackMetadata.fromJson)
          .toList()
        ..sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );

  CloudResume? resume(String owner) {
    final rows = _db.select(
      'SELECT revision, data FROM cloud_state WHERE owner = ? AND entity = ?',
      [owner, 'resume'],
    );
    if (rows.isEmpty) return null;
    final data = _decoded(rows.single['data'] as String);
    return (
      track: TrackMetadata.fromJson(data),
      position: Duration(milliseconds: data['position_ms'] as int),
      deviceId: data['device_id'] as String,
      revision: rows.single['revision'] as int,
      updatedAt: DateTime.tryParse(data['updated_at'] as String? ?? ''),
    );
  }

  List<CloudResume> history(String owner) {
    final rows = _db.select(
      '''
      SELECT revision, data FROM cloud_state
      WHERE owner = ? AND (entity LIKE 'history:%' OR entity = 'resume')
      ORDER BY revision DESC
    ''',
      [owner],
    );
    final pending = _db.select(
      "SELECT sequence, data FROM cloud_outbox WHERE owner = ? AND kind = 'resume' ORDER BY sequence DESC",
      [owner],
    );
    final entries = <String, CloudResume>{};
    for (final row in [...pending, ...rows]) {
      final data = _decoded(row['data'] as String);
      final track = TrackMetadata.fromJson(data);
      entries.putIfAbsent(
        track.key,
        () => (
          track: track,
          position: Duration(milliseconds: data['position_ms'] as int),
          deviceId: data['device_id'] as String? ?? deviceFor(owner),
          revision: row.keys.contains('revision')
              ? row['revision'] as int
              : -(row['sequence'] as int),
          updatedAt: DateTime.tryParse(data['updated_at'] as String? ?? ''),
        ),
      );
    }
    return entries.values.toList();
  }

  String? savedQueue(String owner) =>
      _db.select(
            "SELECT data FROM cloud_state WHERE owner = ? AND entity = 'playback_queue'",
            [owner],
          ).firstOrNull?['data']
          as String?;

  void saveQueue(String owner, String queue) => _db.execute(
    "INSERT OR REPLACE INTO cloud_state(owner, entity, revision, data) VALUES (?, 'playback_queue', 0, ?)",
    [owner, queue],
  );

  int pendingCount(String owner) =>
      _db.select('SELECT count(*) AS total FROM cloud_outbox WHERE owner = ?', [
            owner,
          ]).single['total']
          as int;

  void queue(String owner, SyncKind kind, Map<String, Object?> data) {
    final entity = syncEntity(kind, data);
    _transaction(() {
      // An offline listen still belongs in this profile if a newer device wins the resume conflict.
      if (kind == SyncKind.resume) {
        _apply(owner, 'history:${data['track_key']}', 0, {
          ...data,
          'device_id': deviceFor(owner),
        });
      }
      final rows = _db.select(
        '''
        SELECT sequence, data FROM cloud_outbox WHERE owner = ? AND entity = ? AND attempted = 0
        ORDER BY sequence DESC LIMIT 1
        ''',
        [owner, entity],
      );
      if (rows.isNotEmpty &&
          (kind != SyncKind.resume ||
              _decoded(rows.single['data'] as String)['track_key'] ==
                  data['track_key'])) {
        _db.execute('UPDATE cloud_outbox SET data = ? WHERE sequence = ?', [
          jsonEncode(data),
          rows.single['sequence'],
        ]);
        return;
      }
      final committed = _db.select(
        'SELECT revision FROM cloud_state WHERE owner = ? AND entity = ?',
        [owner, entity],
      );
      _db.execute(
        '''
        INSERT INTO cloud_outbox(owner, entity, kind, id, base_revision, data)
        VALUES (?, ?, ?, ?, ?, ?)
        ''',
        [
          owner,
          entity,
          kind.name,
          newSyncId(),
          committed.isEmpty ? 0 : committed.single['revision'],
          jsonEncode(data),
        ],
      );
    });
  }

  SyncMutation? next(String owner) => _transaction(() {
    final rows = _db.select(
      '''
      SELECT * FROM cloud_outbox WHERE owner = ? ORDER BY sequence LIMIT 1
      ''',
      [owner],
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    _db.execute('UPDATE cloud_outbox SET attempted = 1 WHERE sequence = ?', [
      row['sequence'],
    ]);
    return SyncMutation(
      id: row['id'] as String,
      owner: owner,
      kind: SyncKind.values.byName(row['kind'] as String),
      baseRevision: row['base_revision'] as int,
      data: _decoded(row['data'] as String),
    );
  });

  void applyPage(String owner, SyncPage page) => _transaction(() {
    for (final change in page.changes) {
      _apply(owner, change.entity, change.revision, change.data);
    }
    _db.execute(
      'UPDATE cloud_accounts SET cursor = max(cursor, ?) WHERE owner = ?',
      [page.cursor, owner],
    );
  });

  void acknowledge(
    SyncMutation mutation,
    MutationResult result,
    String device,
  ) => _transaction(() {
    if (!result.applied) {
      // Later edits to this entity were based on the same stale server value.
      _db.execute('DELETE FROM cloud_outbox WHERE owner = ? AND entity = ?', [
        mutation.owner,
        mutation.entity,
      ]);
      return;
    }
    final revision = result.revision!;
    _apply(mutation.owner, mutation.entity, revision, {
      ...mutation.data,
      if (mutation.kind == SyncKind.resume) 'device_id': device,
    });
    _db.execute('DELETE FROM cloud_outbox WHERE owner = ? AND id = ?', [
      mutation.owner,
      mutation.id,
    ]);
    _db.execute(
      '''
      UPDATE cloud_outbox SET base_revision = ? WHERE owner = ? AND entity = ? AND attempted = 0
      ''',
      [revision, mutation.owner, mutation.entity],
    );
  });

  void _apply(
    String owner,
    String entity,
    int revision,
    Map<String, Object?> data,
  ) {
    _db.execute(
      '''
      INSERT INTO cloud_state(owner, entity, revision, data) VALUES (?, ?, ?, ?)
      ON CONFLICT(owner, entity) DO UPDATE SET revision = excluded.revision, data = excluded.data
        WHERE cloud_state.revision <= excluded.revision
      ''',
      [owner, entity, revision, jsonEncode(data)],
    );
    if (entity == 'resume') {
      _apply(owner, 'history:${data['track_key']}', revision, data);
    }
  }

  T _transaction<T>(T Function() action) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      final result = action();
      _db.execute('COMMIT');
      return result;
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  Map<String, Object?> _decoded(String text) =>
      Map<String, Object?>.from(jsonDecode(text) as Map);

  Future<String?> exportData(String owner) async {
    final liked = favorites(owner);
    final last = resume(owner);
    final stateRows = _db.select(
      "SELECT entity, revision, data FROM cloud_state WHERE owner = ? AND entity <> 'playback_queue'",
      [owner],
    );
    final outboxRows = _db.select(
      'SELECT sequence, kind, entity, base_revision, data FROM cloud_outbox WHERE owner = ?',
      [owner],
    );
    final account = _db.select(
      'SELECT device_id, cursor FROM cloud_accounts WHERE owner = ?',
      [owner],
    );

    final data = {
      'owner': owner,
      'queue': jsonDecode(savedQueue(owner) ?? '[]'),
      'favorites': liked.map((f) => f.toJson()).toList(),
      'resume': last == null
          ? null
          : {
              ...last.track.toJson(),
              'position_ms': last.position.inMilliseconds,
            },
      'state': stateRows
          .map(
            (r) => {
              'entity': r['entity'],
              'revision': r['revision'],
              'data': _decoded(r['data'] as String),
            },
          )
          .toList(),
      'outbox': outboxRows
          .map(
            (r) => {
              'sequence': r['sequence'],
              'kind': r['kind'],
              'entity': r['entity'],
              'base_revision': r['base_revision'],
              'data': _decoded(r['data'] as String),
            },
          )
          .toList(),
      'account': account.isNotEmpty
          ? {
              'device_id': account.single['device_id'],
              'cursor': account.single['cursor'],
            }
          : null,
    };
    return jsonEncode(data);
  }

  Future<void> deleteData(String owner) async {
    _transaction(() {
      _db.execute('DELETE FROM cloud_outbox WHERE owner = ?', [owner]);
      _db.execute('DELETE FROM cloud_relinks WHERE owner = ?', [owner]);
      _db.execute('DELETE FROM cloud_state WHERE owner = ?', [owner]);
      _db.execute('DELETE FROM cloud_accounts WHERE owner = ?', [owner]);
    });
  }

  void close() => _db.close();
}
