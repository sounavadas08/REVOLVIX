import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;

import '../library/local_library.dart';
import 'provider_contracts.dart';
import 'recording_matcher.dart';

class OpenSubsonicConfig {
  const OpenSubsonicConfig({
    required this.origin,
    required this.username,
    required this.secret,
    this.useApiKey = false,
  });

  final Uri origin;
  final String username;
  final String secret;
  final bool useApiKey;

  static OpenSubsonicConfig parse({
    required String url,
    required String username,
    required String secret,
    bool useApiKey = false,
  }) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const FormatException('Enter a valid server URL.');
    }
    final isLoopback =
        uri.host == '127.0.0.1' || uri.host == 'localhost' || uri.host == '::1';
    if (uri.scheme != 'https' && !(isLoopback && uri.scheme == 'http')) {
      throw const FormatException(
        'Remote OpenSubsonic servers must use HTTPS.',
      );
    }
    final trimmedUser = username.trim();
    if (!useApiKey && trimmedUser.isEmpty) {
      throw const FormatException('Enter your server username.');
    }
    if (secret.isEmpty) {
      throw FormatException(
        useApiKey ? 'Enter your OpenSubsonic API key.' : 'Enter your password.',
      );
    }
    final cleanPath = uri.path.endsWith('/') && uri.path.length > 1
        ? uri.path.substring(0, uri.path.length - 1)
        : (uri.path == '/' ? '' : uri.path);
    return OpenSubsonicConfig(
      origin: uri.replace(path: cleanPath),
      username: trimmedUser,
      secret: secret,
      useApiKey: useApiKey,
    );
  }

  Map<String, Object?> toJson() => {
    'origin': origin.toString(),
    'username': username,
    'secret': secret,
    'use_api_key': useApiKey,
  };

  static OpenSubsonicConfig? fromJson(Map<String, Object?> data) {
    final origin = data['origin'] as String?;
    final username = data['username'] as String?;
    final secret = data['secret'] as String?;
    final useApiKey = data['use_api_key'] == true;
    if (origin == null || secret == null) return null;
    try {
      return parse(
        url: origin,
        username: username ?? '',
        secret: secret,
        useApiKey: useApiKey,
      );
    } on FormatException {
      return null;
    }
  }
}

class OpenSubsonicCapabilities {
  const OpenSubsonicCapabilities({
    this.streamRole = true,
    this.downloadRole = false,
    this.supportsApiKey = false,
  });

  final bool streamRole;
  final bool downloadRole;
  final bool supportsApiKey;
}

class OpenSubsonicStore {
  static const _storageKey = 'revolvix.opensubsonic.config';
  final _vault = const FlutterSecureStorage();

  Future<OpenSubsonicConfig?> load() async {
    final raw = await _vault.read(key: _storageKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = Map<String, Object?>.from(jsonDecode(raw) as Map);
      return OpenSubsonicConfig.fromJson(map);
    } on Object {
      return null;
    }
  }

  Future<void> save(OpenSubsonicConfig config) =>
      _vault.write(key: _storageKey, value: jsonEncode(config.toJson()));

  Future<void> clear() => _vault.delete(key: _storageKey);
}

class OpenSubsonicProvider
    implements MetadataSearchProvider, PlaybackResolver, MediaDownloader {
  OpenSubsonicProvider(this.config, {HttpClient? client})
    : _client = client ?? HttpClient();

  final OpenSubsonicConfig config;
  final HttpClient _client;
  OpenSubsonicCapabilities _capabilities = const OpenSubsonicCapabilities();
  static const _timeout = Duration(seconds: 12);

  OpenSubsonicCapabilities get capabilities => _capabilities;

  @override
  ProviderSource get source => ProviderSource.opensubsonic;

  Future<OpenSubsonicCapabilities> verifyConnection() async {
    await _getJson('ping.view');
    var streamRole = true;
    var downloadRole = false;
    var supportsApiKey = config.useApiKey;
    try {
      final ext = await _getJson('getOpenSubsonicExtensions.view');
      final list = ext['openSubsonicExtensions'];
      if (list is List) {
        supportsApiKey |= list.any(
          (item) => item is Map && item['name'] == 'apiKeyAuthentication',
        );
      }
    } on Object {
      // Optional extension discovery.
    }
    if (config.username.isNotEmpty) {
      try {
        final userResp = await _getJson('getUser.view', {
          'username': config.username,
        });
        final user = userResp['user'];
        if (user is Map) {
          streamRole = user['streamRole'] != false;
          downloadRole = user['downloadRole'] == true;
        }
      } on Object {
        // Keep conservative defaults if getUser is restricted.
      }
    }
    _capabilities = OpenSubsonicCapabilities(
      streamRole: streamRole,
      downloadRole: downloadRole,
      supportsApiKey: supportsApiKey,
    );
    return _capabilities;
  }

  @override
  Future<SearchResults> search(String query, {int limit = 20}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return SearchResults(source: source, items: const []);
    }
    try {
      final body = await _getJson('search3.view', {
        'query': trimmed,
        'songCount': '${limit.clamp(1, 50)}',
        'artistCount': '0',
        'albumCount': '0',
      });
      final searchResult = body['searchResult3'];
      final songs = searchResult is Map ? searchResult['song'] : null;
      if (songs is! List) {
        return SearchResults(
          source: source,
          items: const [],
          attribution: 'Personal server (${config.origin.host})',
        );
      }
      final items = <CatalogItem>[];
      for (final raw in songs) {
        if (raw is! Map) continue;
        final id = raw['id']?.toString();
        final title = raw['title']?.toString();
        if (id == null || id.isEmpty || title == null || title.isEmpty) {
          continue;
        }
        final seconds = raw['duration'];
        final coverId = raw['coverArt']?.toString();
        final suffix = raw['suffix']?.toString().toLowerCase();
        final extension =
            suffix != null && LocalLibrary.extensions.contains(suffix)
            ? suffix
            : null;
        items.add(
          CatalogItem(
            source: source,
            externalId: id,
            historyScope: sha256
                .convert(utf8.encode(config.origin.toString()))
                .toString(),
            title: title,
            artist: raw['artist']?.toString() ?? '',
            album: raw['album']?.toString() ?? '',
            duration: seconds is int && seconds > 0
                ? Duration(seconds: seconds)
                : null,
            artworkUrl: coverId == null || coverId.isEmpty
                ? null
                : _endpoint('getCoverArt.view', {
                    'id': coverId,
                    'size': '300',
                  }).toString(),
            variant: detectVariant(title),
            streamable: _capabilities.streamRole,
            downloadable: _capabilities.downloadRole && extension != null,
            attributionLabel: config.origin.host,
            fileExtension: extension,
          ),
        );
      }
      return SearchResults(
        source: source,
        items: items,
        attribution: 'Personal server (${config.origin.host})',
      );
    } on OpenSubsonicException catch (error) {
      return SearchResults(
        source: source,
        items: const [],
        error: error.message,
      );
    } on TimeoutException {
      return SearchResults(
        source: source,
        items: const [],
        error: 'OpenSubsonic search timed out.',
      );
    } on Object {
      return SearchResults(
        source: source,
        items: const [],
        error: 'Could not reach your OpenSubsonic server.',
      );
    }
  }

  @override
  Future<ResolvedPlayback> resolvePlayback(CatalogItem item) async {
    if (item.source != source) {
      return const ResolvedPlayback(
        unavailableReason: 'Track does not belong to this OpenSubsonic server.',
      );
    }
    if (!_capabilities.streamRole) {
      return const ResolvedPlayback(
        unavailableReason:
            'Streaming is disabled for this OpenSubsonic account.',
      );
    }
    return ResolvedPlayback(
      uri: _endpoint('stream.view', {'id': item.externalId}),
    );
  }

  @override
  Future<ImportResult> downloadToLibrary(
    CatalogItem item,
    LocalLibrary library,
  ) async {
    if (!_capabilities.downloadRole) {
      throw const OpenSubsonicException(
        'Downloading is disabled for this OpenSubsonic account.',
      );
    }
    final extension = item.fileExtension;
    if (extension == null || !LocalLibrary.extensions.contains(extension)) {
      throw const OpenSubsonicException(
        'This track format cannot be imported into the offline library.',
      );
    }
    final uri = _endpoint('download.view', {'id': item.externalId});
    final stage = await Directory.systemTemp.createTemp('revolvix-dl-');
    try {
      final request = await _client.getUrl(uri).timeout(_timeout);
      final response = await request.close().timeout(
        const Duration(minutes: 2),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw const OpenSubsonicException(
          'Could not download this track from the server.',
        );
      }
      final safeTitle = item.title
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
          .trim();
      final name =
          '${safeTitle.isEmpty ? item.externalId : safeTitle}.$extension';
      final file = File(p.join(stage.path, name));
      await response.cast<List<int>>().pipe(file.openWrite());
      return await library.importFiles([XFile(file.path, name: name)]);
    } finally {
      await stage.delete(recursive: true);
    }
  }

  Uri _endpoint(String view, [Map<String, String> extra = const {}]) {
    final basePath = config.origin.path;
    final path = '$basePath/rest/$view'.replaceAll('//', '/');
    return config.origin.replace(
      path: path,
      queryParameters: {
        ..._authParams(),
        'v': '1.16.1',
        'c': 'REVOLVIX',
        'f': 'json',
        ...extra,
      },
    );
  }

  Map<String, String> _authParams() {
    if (config.useApiKey) {
      return {'apiKey': config.secret};
    }
    final salt = _randomSalt();
    final token = md5.convert(utf8.encode('${config.secret}$salt')).toString();
    return {'u': config.username, 't': token, 's': salt};
  }

  static String _randomSalt() {
    final random = Random.secure();
    return List.generate(
      12,
      (_) => random.nextInt(36).toRadixString(36),
    ).join();
  }

  Future<Map<String, Object?>> _getJson(
    String view, [
    Map<String, String> extra = const {},
  ]) async {
    final uri = _endpoint(view, extra);
    final request = await _client.getUrl(uri).timeout(_timeout);
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final response = await request.close().timeout(_timeout);
    final raw = await response.transform(utf8.decoder).join().timeout(_timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw const OpenSubsonicException(
        'The OpenSubsonic server rejected the request.',
      );
    }
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const OpenSubsonicException(
        'Unexpected response from the OpenSubsonic server.',
      );
    }
    final root = decoded['subsonic-response'];
    if (root is! Map) {
      throw const OpenSubsonicException(
        'Unexpected response from the OpenSubsonic server.',
      );
    }
    if (root['status'] != 'ok') {
      final err = root['error'];
      final code = err is Map ? err['code'] : null;
      throw OpenSubsonicException(
        code == 40 || code == 41 || code == 44
            ? 'Check your OpenSubsonic username, password, or API key.'
            : 'The OpenSubsonic server returned an error.',
      );
    }
    return Map<String, Object?>.from(root);
  }

  static String redactUrl(Uri uri) => uri
      .replace(
        queryParameters: {
          for (final entry in uri.queryParameters.entries)
            entry.key: const {'t', 's', 'p', 'apiKey'}.contains(entry.key)
                ? '[REDACTED]'
                : entry.value,
        },
      )
      .toString();

  void close() => _client.close(force: true);
}

class OpenSubsonicException implements Exception {
  const OpenSubsonicException(this.message);
  final String message;
}
