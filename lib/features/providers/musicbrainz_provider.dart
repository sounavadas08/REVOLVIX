import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'provider_contracts.dart';
import 'recording_matcher.dart';

class MusicBrainzProvider implements MetadataSearchProvider {
  MusicBrainzProvider({HttpClient? client}) : _client = client ?? HttpClient();

  final HttpClient _client;
  static const _timeout = Duration(seconds: 10);
  static const _userAgent = 'REVOLVIX/0.1.0 (https://revolvix.app)';

  @override
  ProviderSource get source => ProviderSource.musicbrainz;

  @override
  Future<SearchResults> search(
    String query, {
    int limit = 20,
    bool fuzzy = false,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return SearchResults(source: source, items: const []);
    }
    final luceneQuery = fuzzy ? _toFuzzyQuery(trimmed) : trimmed;
    final cappedLimit = limit.clamp(1, 25);
    final uri = Uri.https('musicbrainz.org', '/ws/2/recording/', {
      'query': luceneQuery,
      'fmt': 'json',
      'limit': '$cappedLimit',
    });
    try {
      final request = await _client.getUrl(uri).timeout(_timeout);
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(_timeout);
      final body = await response.transform(utf8.decoder).join().timeout(_timeout);
      if (response.statusCode == 503 || response.statusCode == 429) {
        return SearchResults(
          source: source,
          items: const [],
          error: 'MusicBrainz is rate-limiting requests. Try again in a moment.',
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return SearchResults(
          source: source,
          items: const [],
          error: 'Online catalog search is temporarily unavailable.',
        );
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map) {
        return SearchResults(
          source: source,
          items: const [],
          error: 'Received an unexpected response from MusicBrainz.',
        );
      }
      final recordings = decoded['recordings'];
      if (recordings is! List) {
        return SearchResults(source: source, items: const []);
      }
      final items = <CatalogItem>[];
      for (final raw in recordings) {
        if (raw is! Map) continue;
        final id = raw['id'];
        final title = raw['title'];
        if (id is! String || id.isEmpty || title is! String || title.isEmpty) {
          continue;
        }
        final artist = _readArtists(raw['artist-credit']);
        final release = _firstRelease(raw['releases']);
        final releaseId = release?['id'] as String?;
        final album = release?['title'] as String? ?? '';
        final length = raw['length'];
        final disambiguation = raw['disambiguation'] as String? ?? '';
        final isrcs = raw['isrcs'];
        final isrc = isrcs is List && isrcs.isNotEmpty && isrcs.first is String
            ? isrcs.first as String
            : null;
        items.add(
          CatalogItem(
            source: source,
            externalId: id,
            title: title,
            artist: artist,
            album: album,
            duration: length is int && length > 0
                ? Duration(milliseconds: length)
                : null,
            artworkUrl: releaseId == null || releaseId.isEmpty
                ? null
                : 'https://coverartarchive.org/release/$releaseId/front-250',
            isrc: isrc,
            mbid: id,
            variant: detectVariant('$title $disambiguation'),
            attributionLabel: 'MusicBrainz',
            externalUrl: Uri.https('musicbrainz.org', '/recording/$id'),
          ),
        );
      }
      return SearchResults(
        source: source,
        items: items,
        attribution: 'Catalog metadata via MusicBrainz & Cover Art Archive',
      );
    } on TimeoutException {
      return SearchResults(
        source: source,
        items: const [],
        error: 'Online catalog search timed out. Check your connection.',
      );
    } on Object {
      return SearchResults(
        source: source,
        items: const [],
        error: 'Could not reach the online catalog. Check your connection.',
      );
    }
  }

  static String _readArtists(Object? rawCredits) {
    if (rawCredits is! List) return '';
    final buffer = StringBuffer();
    for (final credit in rawCredits) {
      if (credit is! Map) continue;
      final name = credit['name'];
      final artistMap = credit['artist'];
      final label = name is String && name.isNotEmpty
          ? name
          : (artistMap is Map ? artistMap['name'] as String? : null);
      if (label != null && label.isNotEmpty) {
        buffer.write(label);
        final joinPhrase = credit['joinphrase'];
        if (joinPhrase is String && joinPhrase.isNotEmpty) {
          buffer.write(joinPhrase);
        }
      }
    }
    return buffer.toString().trim();
  }

  static Map<Object?, Object?>? _firstRelease(Object? rawReleases) {
    if (rawReleases is! List || rawReleases.isEmpty) return null;
    final first = rawReleases.first;
    return first is Map ? first : null;
  }

  static String _toFuzzyQuery(String raw) {
    final words = raw
        .replaceAll(RegExp(r'[^a-zA-Z0-9\s]'), ' ')
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.length >= 2);
    final terms = words.map((word) => '$word~').join(' AND ');
    return terms.isEmpty ? raw : terms;
  }

  void close() => _client.close(force: true);
}
