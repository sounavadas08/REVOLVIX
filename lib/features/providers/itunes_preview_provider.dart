import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'provider_contracts.dart';
import 'recording_matcher.dart';

class ItunesPreviewProvider
    implements MetadataSearchProvider, PlaybackResolver {
  ItunesPreviewProvider({HttpClient? client})
    : _client = client ?? HttpClient();

  final HttpClient _client;
  static const _timeout = Duration(seconds: 10);

  @override
  ProviderSource get source => ProviderSource.itunes;

  @override
  Future<SearchResults> search(String query, {int limit = 12}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return SearchResults(source: source, items: const []);
    }
    final uri = Uri.https('itunes.apple.com', '/search', {
      'term': trimmed,
      'media': 'music',
      'entity': 'song',
      'limit': '${limit.clamp(1, 20)}',
    });
    try {
      final request = await _client.getUrl(uri).timeout(_timeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(_timeout);
      final raw = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return SearchResults(
          source: source,
          items: const [],
          error: 'Preview catalog search is temporarily unavailable.',
        );
      }
      final decoded = jsonDecode(raw);
      final results = decoded is Map ? decoded['results'] : null;
      if (results is! List) {
        return SearchResults(source: source, items: const []);
      }
      final items = <CatalogItem>[];
      for (final item in results) {
        if (item is! Map) continue;
        final id = item['trackId']?.toString();
        final title = item['trackName']?.toString().trim();
        if (id == null || id.isEmpty || title == null || title.isEmpty) {
          continue;
        }
        final millis = item['trackTimeMillis'];
        final art = item['artworkUrl100']?.toString().replaceFirst(
          '100x100bb',
          '300x300bb',
        );
        final viewUrl = Uri.tryParse(item['trackViewUrl']?.toString() ?? '');
        final officialUrl =
            viewUrl != null &&
                viewUrl.scheme == 'https' &&
                viewUrl.userInfo.isEmpty &&
                const {
                  'music.apple.com',
                  'itunes.apple.com',
                }.contains(viewUrl.host)
            ? viewUrl
            : null;
        items.add(
          CatalogItem(
            source: source,
            externalId: id,
            title: title,
            artist: item['artistName']?.toString() ?? '',
            album: item['collectionName']?.toString() ?? '',
            duration: millis is int && millis > 0
                ? Duration(milliseconds: millis)
                : null,
            artworkUrl: art,
            variant: detectVariant(title),
            attributionLabel: 'Apple Music catalog',
            externalUrl: officialUrl,
          ),
        );
      }
      return SearchResults(
        source: source,
        items: items,
        attribution: 'Recording metadata via iTunes Search',
      );
    } on TimeoutException {
      return SearchResults(
        source: source,
        items: const [],
        error: 'Preview catalog search timed out.',
      );
    } on Object {
      return SearchResults(
        source: source,
        items: const [],
        error: 'Could not reach the preview catalog.',
      );
    }
  }

  @override
  Future<ResolvedPlayback> resolvePlayback(CatalogItem item) async {
    return const ResolvedPlayback(
      unavailableReason: 'No playable source found for this recording.',
    );
  }

  void close() => _client.close(force: true);
}
