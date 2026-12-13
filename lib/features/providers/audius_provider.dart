import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'provider_contracts.dart';
import 'recording_matcher.dart';

class AudiusProvider implements MetadataSearchProvider, PlaybackResolver {
  AudiusProvider({HttpClient? client}) : _client = client ?? HttpClient();

  final HttpClient _client;
  static const _timeout = Duration(seconds: 10);
  static const _appName = 'REVOLVIX';

  @override
  ProviderSource get source => ProviderSource.audius;

  @override
  Future<SearchResults> search(String query, {int limit = 15}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return SearchResults(source: source, items: const []);
    }
    final uri = Uri.https('api.audius.co', '/v1/tracks/search', {
      'query': trimmed,
      'app_name': _appName,
      'limit': '${limit.clamp(1, 25)}',
    });
    try {
      final request = await _client.getUrl(uri).timeout(_timeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(_timeout);
      final raw = await response.transform(utf8.decoder).join().timeout(_timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return SearchResults(
          source: source,
          items: const [],
          error: 'Audius search is temporarily unavailable.',
        );
      }
      final decoded = jsonDecode(raw);
      final data = decoded is Map ? decoded['data'] : null;
      if (data is! List) {
        return SearchResults(source: source, items: const []);
      }
      final items = <CatalogItem>[];
      for (final item in data) {
        if (item is! Map) continue;
        final id = item['id']?.toString();
        final title = item['title']?.toString().trim();
        if (id == null || id.isEmpty || title == null || title.isEmpty) {
          continue;
        }
        final access = item['access'];
        final accessStream = access is Map ? access['stream'] != false : true;
        final isStreamable =
            item['is_streamable'] != false &&
            item['is_available'] != false &&
            item['is_stream_gated'] != true &&
            accessStream;
        if (!isStreamable) continue;

        final user = item['user'];
        final artist = user is Map
            ? (user['name']?.toString().trim().isNotEmpty == true
                  ? user['name'].toString().trim()
                  : user['handle']?.toString() ?? '')
            : '';
        final artwork = item['artwork'];
        final artworkUrl = artwork is Map
            ? (artwork['480x480'] ?? artwork['150x150'])?.toString()
            : null;
        final streamMap = item['stream'];
        final directStream = streamMap is Map
            ? streamMap['url']?.toString()
            : null;
        final streamUri = directStream != null && directStream.startsWith('https://')
            ? directStream
            : Uri.https('api.audius.co', '/v1/tracks/$id/stream', {
                'app_name': _appName,
              }).toString();
        final seconds = item['duration'];
        final permalink = item['permalink']?.toString();

        items.add(
          CatalogItem(
            source: source,
            externalId: id,
            title: title,
            artist: artist,
            album: item['genre']?.toString() ?? '',
            duration: seconds is int && seconds > 0
                ? Duration(seconds: seconds)
                : null,
            artworkUrl: artworkUrl,
            isrc: item['isrc']?.toString(),
            variant: detectVariant(title),
            streamable: true,
            streamUrl: streamUri,
            qualityLabel: '320 kbps stream',
            attributionLabel: 'Audius',
            externalUrl: permalink == null || permalink.isEmpty
                ? null
                : Uri.https('audius.co', permalink),
          ),
        );
      }
      return SearchResults(
        source: source,
        items: items,
        attribution: 'Independent streams via Audius',
      );
    } on TimeoutException {
      return SearchResults(
        source: source,
        items: const [],
        error: 'Audius search timed out.',
      );
    } on Object {
      return SearchResults(
        source: source,
        items: const [],
        error: 'Could not reach Audius.',
      );
    }
  }

  @override
  Future<ResolvedPlayback> resolvePlayback(CatalogItem item) async {
    final raw = item.streamUrl;
    final uri = raw == null ? null : Uri.tryParse(raw);
    if (uri == null || uri.scheme != 'https') {
      return const ResolvedPlayback(
        unavailableReason: 'This Audius stream is unavailable.',
      );
    }
    return ResolvedPlayback(uri: uri);
  }

  void close() => _client.close(force: true);
}
