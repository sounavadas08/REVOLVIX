import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'provider_contracts.dart';
import 'recording_matcher.dart';

typedef SpotifyList = ({String id, String name, bool owned});
typedef ImportResult = ({List<CatalogItem> songs, int skipped});

class ImportFailure implements Exception {
  const ImportFailure(this.message);
  final String message;
}

/// Tokens live only for the duration of the import screen.
class SpotifyImport {
  SpotifyImport(this.clientId, {http.Client? client})
    : _client = client ?? http.Client();
  final String clientId;
  final http.Client _client;
  HttpServer? _listener;
  String? _token;
  bool _closed = false;
  final _owned = <String>{};
  static const _timeout = Duration(seconds: 20);
  static String _random() {
    final random = Random.secure();
    return base64Url.encode(List.generate(48, (_) => random.nextInt(256)));
  }

  Future<List<SpotifyList>> login({Future<bool> Function(Uri)? open}) async {
    final verifier = _random();
    final state = _random();
    final challenge = base64Url
        .encode(sha256.convert(ascii.encode(verifier)).bytes)
        .replaceAll('=', '');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    if (_closed) {
      await server.close(force: true);
      throw const ImportFailure('Cancelled');
    }
    _listener = server;
    final redirect = Uri.http(
      '127.0.0.1:${server.port}',
      '/callback',
    ).toString();
    final url = Uri.https('accounts.spotify.com', '/authorize', {
      'client_id': clientId,
      'response_type': 'code',
      'redirect_uri': redirect,
      'state': state,
      'scope': 'playlist-read-private playlist-read-collaborative',
      'code_challenge_method': 'S256',
      'code_challenge': challenge,
      'show_dialog': 'true',
    });
    late String code;
    try {
      if (!await (open?.call(url) ??
          launchUrl(url, mode: LaunchMode.externalApplication))) {
        throw const ImportFailure('Could not open your browser.');
      }
      final request = await server
          .firstWhere((r) {
            if (r.method == 'GET' &&
                r.uri.path == '/callback' &&
                r.uri.queryParameters['state'] == state) {
              return true;
            }
            r.response.statusCode = 400;
            unawaited(r.response.close());
            return false;
          })
          .timeout(const Duration(minutes: 3));
      code = request.uri.queryParameters['code'] ?? '';
      request.response.headers.set('Cache-Control', 'no-store');
      request.response.write(
        code.isEmpty
            ? 'Sign-in cancelled. Return to REVOLVIX.'
            : 'Return to REVOLVIX to finish importing.',
      );
      await request.response.close();
      if (code.isEmpty) throw const ImportFailure('Spotify sign-in cancelled.');
    } finally {
      await server.close(force: true);
      _listener = null;
    }
    final response = await _client
        .post(
          Uri.https('accounts.spotify.com', '/api/token'),
          body: {
            'client_id': clientId,
            'grant_type': 'authorization_code',
            'code': code,
            'redirect_uri': redirect,
            'code_verifier': verifier,
          },
        )
        .timeout(_timeout);
    final token = _read(response)['access_token'];
    if (token is! String || token.isEmpty || _closed) {
      throw const ImportFailure('Sign in again.');
    }
    _token = token;
    return playlists();
  }

  Map _read(http.Response response) {
    if (response.statusCode != 200) {
      throw ImportFailure(switch (response.statusCode) {
        403 => 'Spotify denied access. Check test users and permissions.',
        429 => 'Spotify is busy. Please retry later.',
        _ => 'Spotify request failed. Sign in again.',
      });
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map;
  }

  Future<Map> _get(String path, [int? offset]) async {
    if (_token == null || _closed) throw const ImportFailure('Sign in again.');
    final uri = Uri.https(
      'api.spotify.com',
      '/v1/$path',
      offset == null ? null : {'offset': '$offset', 'limit': '50'},
    );
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers['Authorization'] = 'Bearer $_token';
    return _read(
      await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(_timeout),
    );
  }

  Stream<dynamic> _pages(String path) async* {
    var offset = 0;
    while (true) {
      final data = await _get(path, offset);
      final entries = data['items'] as List;
      yield* Stream.fromIterable(entries);
      if (data['next'] == null || entries.isEmpty) return;
      offset += entries.length;
    }
  }

  Future<List<SpotifyList>> playlists() async {
    final me = (await _get('me'))['id'];
    if (me is! String || me.isEmpty) {
      throw const ImportFailure('Spotify profile unavailable.');
    }
    final lists = <SpotifyList>[];
    await for (final p in _pages('me/playlists')) {
      if (p is! Map || p['id'] is! String || p['name'] is! String) continue;
      lists.add((
        id: p['id'] as String,
        name: p['name'] as String,
        owned: p['owner']?['id'] == me,
      ));
    }
    _owned
      ..clear()
      ..addAll(lists.where((p) => p.owned).map((p) => p.id));
    return lists;
  }

  Future<ImportResult> transfer(
    String id,
    Future<SearchResults> Function(String) search,
    void Function(int) progress,
  ) async {
    if (!_owned.contains(id) || !RegExp(r'^[a-zA-Z0-9]+$').hasMatch(id)) {
      throw const ImportFailure('Select a playlist you own.');
    }
    final rows = await _pages('playlists/$id/items').toList();
    final matches = List<CatalogItem?>.filled(rows.length, null);
    var next = 0, done = 0;
    Future<void> worker() async {
      while (!_closed && next < rows.length) {
        final index = next++;
        final row = rows[index];
        final track = row is Map ? row['item'] ?? row['track'] : null;
        if (track is Map &&
            track['type'] == 'track' &&
            track['is_local'] != true &&
            row['is_local'] != true &&
            track['artists'] is List) {
          final artist = (track['artists'] as List)
              .whereType<Map>()
              .firstOrNull?['name'];
          final title = track['name'];
          if (title is String &&
              artist is String &&
              title.trim().isNotEmpty &&
              artist.trim().isNotEmpty) {
            final result = await search('$title $artist');
            if (result.error != null) {
              throw const ImportFailure(
                'JioSaavn search failed. Please retry the import.',
              );
            }
            matches[index] = matchSaavn(
              title,
              artist,
              track['duration_ms'] as int?,
              result.items,
            );
          }
        }
        if (!_closed) progress(++done);
      }
    }

    await Future.wait(List.generate(3, (_) => worker()));
    final songs = matches.whereType<CatalogItem>().toList();
    return (songs: songs, skipped: rows.length - songs.length);
  }

  void close() {
    _closed = true;
    _token = null;
    _owned.clear();
    _listener?.close(force: true);
    _client.close();
  }
}

CatalogItem? matchSaavn(
  String title,
  String artist,
  int? duration,
  List<CatalogItem> results,
) {
  String key(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true), ' ')
      .trim();
  final name = key(title);
  final singer = key(artist);
  if (name.isEmpty || singer.isEmpty) return null;
  for (final song in results) {
    if (song.source != ProviderSource.jiosaavn ||
        !song.streamable ||
        detectVariant(title) != detectVariant(song.title)) {
      continue;
    }
    if (!song.artist.split(',').map(key).contains(singer) ||
        key(song.title) != name) {
      continue;
    }
    if (duration != null &&
        song.duration != null &&
        (song.duration!.inMilliseconds - duration).abs() > 6000) {
      continue;
    }
    return song;
  }
  return null;
}
