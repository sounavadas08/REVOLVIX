import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:revolvix/features/library/local_library.dart';
import 'package:revolvix/features/online/cloud_account.dart';
import 'package:revolvix/features/online/cloud_transport.dart';
import 'package:revolvix/features/online/library_sync.dart';
import 'package:revolvix/features/online/sync_cache.dart';
import 'package:revolvix/features/online/sync_models.dart';

const _track = TrackMetadata(
  key: '9b09b542d27a9326fcb791d15182714bca7ad13ef5ad89e18e712f14721475fb',
  title: 'A real track in the test library',
  artist: 'Test artist',
  album: '',
);

class _TestServer implements SyncTransport {
  final _accounts = <String, Map<String, SyncChange>>{};
  final _receipts = <String, MutationResult>{};
  var commitCount = 0;
  var loseNextReply = false;
  var offline = false;
  var revoked = false;

  @override
  Future<void> register(String owner, String deviceId) async {
    if (offline) throw const SyncRequestException();
    if (revoked) throw const SyncRequestException(deviceUnavailable: true);
  }

  @override
  Future<SyncPage> pull(String owner, String deviceId, int after) async {
    if (offline) throw const SyncRequestException();
    final changes =
        _accounts[owner]?.values
            .where((change) => change.revision > after)
            .toList() ??
        [];
    changes.sort((first, second) => first.revision.compareTo(second.revision));
    return (
      cursor: changes.isEmpty ? after : changes.last.revision,
      hasMore: false,
      changes: changes,
    );
  }

  @override
  Future<MutationResult> apply(SyncMutation mutation, String deviceId) async {
    if (offline) throw const SyncRequestException();
    final key = '${mutation.owner}:${mutation.id}';
    if (_receipts[key] case final previous?) return previous;
    final items = _accounts.putIfAbsent(mutation.owner, () => {});
    final previous = items[mutation.entity];
    if ((previous?.revision ?? 0) != mutation.baseRevision) {
      return _receipts[key] = (applied: false, revision: null);
    }
    final revision = ++commitCount;
    items[mutation.entity] = SyncChange(
      kind: mutation.kind,
      revision: revision,
      data: {
        ...mutation.data,
        if (mutation.kind == SyncKind.resume) 'device_id': deviceId,
      },
    );
    final result = _receipts[key] = (applied: true, revision: revision);
    if (loseNextReply) {
      loseNextReply = false;
      throw const SyncRequestException();
    }
    return result;
  }

  @override
  Future<List<CloudDevice>> devices(String owner) async => [];

  @override
  Future<void> revoke(
    String owner,
    String deviceId,
    String otherDeviceId,
  ) async {}
}

class _TestDevice {
  _TestDevice(this.directory, _TestServer server)
    : cache = SyncCache.open(directory) {
    sync = LibrarySync(cache, server)..setForeground(false);
  }

  static Future<_TestDevice> create(_TestServer server) async {
    final directory = await Directory.systemTemp.createTemp('revolvix-sync-');
    final device = _TestDevice(directory, server);
    addTearDown(() async {
      device.close();
      await directory.delete(recursive: true);
    });
    return device;
  }

  final Directory directory;
  final SyncCache cache;
  late final LibrarySync sync;
  bool _closed = false;

  void close() {
    if (_closed) return;
    _closed = true;
    sync.dispose();
    cache.close();
  }
}

void main() {
  test(
    'relink waits for server approval before discarding prior pending edits',
    () async {
      final server = _TestServer()..revoked = true;
      final device = await _TestDevice.create(server);
      device.sync.attach('A');
      final oldId = device.sync.deviceId;
      device.sync.setFavorite(_track, true);
      await device.sync.refresh();
      expect(device.sync.status, SyncStatus.revoked);
      expect(await device.sync.registerAgain(), isFalse);
      expect(device.sync.deviceId, oldId);
      expect(device.sync.pending, 1);

      server.revoked = false;
      expect(await device.sync.registerAgain(), isTrue);
      expect(device.sync.deviceId, isNot(oldId));
      expect(device.sync.pending, 0);
    },
  );
  test('online configuration accepts public keys and HTTPS origins only', () {
    expect(CloudConfiguration.parse('', ''), isNull);
    expect(
      CloudConfiguration.parse(
        'https://example.supabase.co/',
        'sb_publishable_test',
      )?.origin.toString(),
      'https://example.supabase.co',
    );
    expect(
      () => CloudConfiguration.parse(
        'http://example.test',
        'sb_publishable_test',
      ),
      throwsFormatException,
    );
    expect(
      () =>
          CloudConfiguration.parse('https://example.test', 'sb_secret_private'),
      throwsFormatException,
    );
    expect(
      () => CloudConfiguration.parse(
        'https://user@example.test',
        'sb_publishable_test',
      ),
      throwsFormatException,
    );
  });

  test(
    'survives restart and replays an acknowledged offline mutation once',
    () async {
      final server = _TestServer();
      final original = await _TestDevice.create(server);
      original.sync.attach('A');
      final deviceId = original.sync.deviceId;
      server.offline = true;
      original.sync.setFavorite(_track, true);
      await original.sync.refresh();
      expect(original.sync.status, SyncStatus.offline);
      expect(original.sync.pending, 1);
      expect(original.sync.isLiked(_track.key), isTrue);
      original.close();

      server.offline = false;
      final restarted = _TestDevice(original.directory, server);
      addTearDown(restarted.close);
      restarted.sync.attach('A');
      expect(restarted.sync.deviceId, deviceId);
      expect(restarted.sync.isLiked(_track.key), isTrue);
      server.loseNextReply = true;
      await restarted.sync.refresh();
      expect(restarted.sync.pending, 1);
      await restarted.sync.refresh();
      expect(restarted.sync.pending, 0);
      expect(server.commitCount, 1);

      final otherDevice = await _TestDevice.create(server);
      otherDevice.sync.attach('B');
      await otherDevice.sync.refresh();
      expect(otherDevice.sync.favorites, isEmpty);
      otherDevice.sync.attach('A');
      await otherDevice.sync.refresh();
      expect(otherDevice.sync.favorites.single.key, _track.key);
      otherDevice.sync.attach(null);
      expect(otherDevice.sync.favorites, isEmpty);
    },
  );

  test('offline listening history survives sign-out, account switching and restart', () async {
    final device = await _TestDevice.create(_TestServer());
    final sync = device.sync..attach('listener');
    const other = TrackMetadata(
      key: 'youtube:fixture123',
      title: 'Second',
      artist: 'Singer',
      album: '',
    );
    sync.saveCheckpoint(_track, const Duration(milliseconds: 12345));
    sync.saveCheckpoint(other, const Duration(seconds: 1));
    sync.saveCheckpoint(other, const Duration(milliseconds: 23456));
    expect(sync.pending, 2);
    sync.attach(null);
    expect(sync.history, isEmpty);
    sync.attach('other');
    expect(sync.history, isEmpty);
    device.close();
    final restarted = _TestDevice(device.directory, _TestServer());
    addTearDown(restarted.close);
    restarted.sync.attach('listener');
    for (var i = 0; i < 2; i++) {
      expect(restarted.sync.history.map((p) => p.track.key), [
        other.key,
        _track.key,
      ]);
      expect(restarted.sync.history.first.position.inMilliseconds, 23456);
      await restarted.sync.refresh();
    }
  });

  test('stale favorite changes cannot overwrite a newer change from another device', () async {
    final server = _TestServer();
    final first = await _TestDevice.create(server);
    final second = await _TestDevice.create(server);
    first.sync.attach('A');
    second.sync.attach('A');
    await first.sync.refresh();
    first.sync.setFavorite(_track, true);
    await first.sync.refresh();
    await second.sync.refresh();

    first.sync.setFavorite(_track, false);
    second.sync.setFavorite(_track, false);
    await second.sync.refresh();
    second.sync.setFavorite(_track, true);
    await second.sync.refresh();
    expect(first.sync.isLiked(_track.key), isFalse);
    await first.sync.refresh();
    expect(first.sync.status, SyncStatus.conflict);
    expect(first.sync.isLiked(_track.key), isTrue);
    expect(first.sync.pending, 0);
    expect(server.commitCount, 3);
  });

  test(
    'shows a remote resume point without uploading a path or cover',
    () async {
      final server = _TestServer();
      final first = await _TestDevice.create(server);
      final second = await _TestDevice.create(server);
      first.sync.attach('A');
      second.sync.attach('A');
      first.sync.saveResume((
        track: LocalTrack(
          id: _track.key,
          title: _track.title,
          artist: _track.artist,
          album: _track.album,
          path: '/private/music/file.wav',
          coverPath: '/private/music/cover.jpg',
          duration: const Duration(minutes: 3),
          liked: false,
        ),
        position: const Duration(seconds: 84),
      ));
      await first.sync.refresh();
      await second.sync.refresh();
      expect(first.sync.resumeOffer, isNull);
      final point = second.sync.resumeOffer!;
      expect(point.track.key, _track.key);
      expect(point.position, const Duration(seconds: 84));
      expect(
        server._accounts['A']!['resume']!.data.keys,
        unorderedEquals([
          'track_key',
          'title',
          'artist',
          'album',
          'duration_ms',
          'position_ms',
          'device_id',
        ]),
      );
      second.sync.dismissResume(point.revision);
      expect(second.sync.resumeOffer, isNull);
    },
  );

  test(
    'auth verification parser handles OTP codes, redirect URLs and UUID codes',
    () {
      expect(
        isAuthCallbackUri(Uri.parse('revolvix://auth-callback?code=abc')),
        isTrue,
      );
      expect(
        isAuthCallbackUri(
          Uri.parse('http://127.0.0.1:54321/auth-callback?code=abc'),
        ),
        isTrue,
      );
      expect(
        isAuthCallbackUri(
          Uri.parse('https://example.com/auth-callback?code=abc'),
        ),
        isFalse,
      );

      expect(parseAuthVerificationInput(' 123456 ').otp, '123456');
      expect(
        parseAuthVerificationInput(
          'http://localhost:3000/?code=e538f774-90bd-4f60-bf8b-fa5fba176bd2',
        ).uri?.queryParameters['code'],
        'e538f774-90bd-4f60-bf8b-fa5fba176bd2',
      );
      expect(
        parseAuthVerificationInput('e538f774-90bd-4f60-bf8b-fa5fba176bd2').code,
        'e538f774-90bd-4f60-bf8b-fa5fba176bd2',
      );
      final invalid = parseAuthVerificationInput('not-a-code');
      expect(invalid.otp, isNull);
      expect(invalid.uri, isNull);
      expect(invalid.code, isNull);
    },
  );
}
