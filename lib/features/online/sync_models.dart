import 'dart:math';

import '../library/local_library.dart';

enum SyncKind { favorite, resume }

class TrackMetadata {
  const TrackMetadata({
    required this.key,
    required this.title,
    required this.artist,
    required this.album,
    this.durationMs,
  });

  factory TrackMetadata.fromLocal(LocalTrack track) => TrackMetadata(
    key: track.id,
    title: _trim(track.title).isEmpty ? 'Untitled track' : _trim(track.title),
    artist: _trim(track.artist),
    album: _trim(track.album),
    durationMs: track.duration?.inMilliseconds.clamp(0, 2147483647),
  );

  factory TrackMetadata.fromJson(Map<String, Object?> data) => TrackMetadata(
    key: data['track_key'] as String,
    title: data['title'] as String,
    artist: data['artist'] as String? ?? '',
    album: data['album'] as String? ?? '',
    durationMs: data['duration_ms'] as int?,
  );

  final String key;
  final String title;
  final String artist;
  final String album;
  final int? durationMs;

  Map<String, Object?> toJson() => {
    'track_key': key,
    'title': title,
    'artist': artist,
    'album': album,
    'duration_ms': durationMs,
  };
}

String _trim(String value) =>
    String.fromCharCodes(value.trim().runes.take(512));

class SyncChange {
  const SyncChange({
    required this.kind,
    required this.revision,
    required this.data,
  });

  factory SyncChange.fromJson(Map<String, Object?> json) => SyncChange(
    kind: SyncKind.values.byName(json['kind'] as String),
    revision: json['revision'] as int,
    data: Map<String, Object?>.from(json['data'] as Map),
  );

  final SyncKind kind;
  final int revision;
  final Map<String, Object?> data;

  String get entity => syncEntity(kind, data);
}

String syncEntity(SyncKind kind, Map<String, Object?> data) => switch (kind) {
  SyncKind.favorite => 'favorite:${data['track_key']}',
  SyncKind.resume => 'resume',
};

typedef SyncPage = ({int cursor, bool hasMore, List<SyncChange> changes});
typedef MutationResult = ({bool applied, int? revision});
typedef CloudResume = ({
  TrackMetadata track,
  Duration position,
  String deviceId,
  int revision,
  DateTime? updatedAt,
});

class SyncMutation {
  const SyncMutation({
    required this.id,
    required this.owner,
    required this.kind,
    required this.baseRevision,
    required this.data,
  });

  final String id;
  final String owner;
  final SyncKind kind;
  final int baseRevision;
  final Map<String, Object?> data;

  String get entity => syncEntity(kind, data);
}

class CloudDevice {
  const CloudDevice({
    required this.id,
    required this.label,
    required this.platform,
    required this.revoked,
  });

  factory CloudDevice.fromJson(Map<String, Object?> data) => CloudDevice(
    id: data['id'] as String,
    label: data['label'] as String,
    platform: data['platform'] as String,
    revoked: data['revoked_at'] != null,
  );

  final String id;
  final String label;
  final String platform;
  final bool revoked;
}

abstract interface class SyncTransport {
  Future<void> register(String owner, String deviceId);
  Future<SyncPage> pull(String owner, String deviceId, int after);
  Future<MutationResult> apply(SyncMutation mutation, String deviceId);
  Future<List<CloudDevice>> devices(String owner);
  Future<void> revoke(String owner, String deviceId, String otherDeviceId);
}

class SyncRequestException implements Exception {
  const SyncRequestException({
    this.deviceUnavailable = false,
    this.configurationError = false,
  });

  final bool deviceUnavailable;
  final bool configurationError;
}

String newSyncId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
