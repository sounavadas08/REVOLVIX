import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'provider_contracts.dart';
import 'recording_matcher.dart';

/// Metadata and first-party song links from the search contract documented by
/// sagarithm/jiosaavn.
class JioSaavnMetadataProvider
    implements MetadataSearchProvider, PlaybackResolver {
  JioSaavnMetadataProvider({
    this.enablePlayback = const bool.fromEnvironment(
      'ENABLE_JIOSAAVN_PLAYBACK',
    ),
    HttpClient Function()? clientFactory,
  }) : _clientFactory = clientFactory ?? (() => HttpClient());

  final bool enablePlayback;
  final HttpClient Function() _clientFactory;

  Future<Object?> _request(Map<String, String> parameters) async {
    final client = _clientFactory()
      ..connectionTimeout = const Duration(seconds: 3);
    try {
      final endpoint = Uri.https('www.jiosaavn.com', '/api.php', {
        '_format': 'json',
        '_marker': '0',
        'ctx': 'web6dot0',
        'api_version': '4',
        ...parameters,
      });
      final request = await client
          .getUrl(endpoint)
          .timeout(const Duration(seconds: 4));
      request.followRedirects = false;
      final response = await request.close().timeout(
        const Duration(seconds: 4),
      );
      if (response.statusCode != 200) return null;
      return jsonDecode(
        await utf8.decoder
            .bind(response)
            .join()
            .timeout(const Duration(seconds: 4)),
      );
    } on Exception {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<ResolvedPlayback> resolvePlayback(CatalogItem item) async {
    const unavailable = ResolvedPlayback(
      unavailableReason: 'JioSaavn audio is unavailable for this track.',
    );
    if (!enablePlayback ||
        item.source != source ||
        !RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(item.externalId)) {
      return unavailable;
    }
    final data = await _request({
      '__call': 'song.getDetails',
      'pids': item.externalId,
    });
    final songs = data is Map ? data['songs'] : null;
    final track = songs is List
        ? songs
              .whereType<Map>()
              .where((row) => row['id'] == item.externalId)
              .firstOrNull
        : null;
    if (track == null || track['type'] != 'song') {
      return unavailable;
    }
    final info = track['more_info'];
    if (info is! Map) return unavailable;
    final rights = info['rights'];
    if (rights is! Map || rights['code'] != 0) return unavailable;
    final media = info['encrypted_media_url'];
    if (media is! String || media.length > 2048) return unavailable;
    try {
      // Repeating the key makes the library's DES-EDE primitive equivalent
      // to the single DES used by the public media URL field.
      final cipher = PaddedBlockCipherImpl(PKCS7Padding(), DESedeEngine());
      cipher.init(
        false,
        PaddedBlockCipherParameters(
          KeyParameter(
            Uint8List.fromList(ascii.encode('383465913834659138346591')),
          ),
          null,
        ),
      );
      final raw = utf8.decode(cipher.process(base64Decode(media.trim())));
      final uri = Uri.tryParse(raw);
      if (uri != null &&
          uri.scheme == 'https' &&
          uri.userInfo.isEmpty &&
          uri.port == 443 &&
          uri.host.endsWith('.saavncdn.com') &&
          const {'.mp4', '.m4a', '.aac'}.any(uri.path.toLowerCase().endsWith)) {
        return ResolvedPlayback(uri: uri);
      }
    } on FormatException {
      return unavailable;
    } on ArgumentError {
      return unavailable;
    }
    return unavailable;
  }

  @override
  ProviderSource get source => ProviderSource.jiosaavn;

  @override
  Future<SearchResults> search(String query, {int limit = 12}) async {
    final data = await _request({
      '__call': 'search.getResults',
      'q': query,
      'p': '1',
      'n': limit.toString(),
    });
    return SearchResults(
      source: source,
      items: [
        if (data is Map && data['results'] is List)
          for (final row in (data['results'] as List).whereType<Map>())
            ?_song(row),
      ],
    );
  }

  CatalogItem? _song(Map row) {
    final id = row['id'];
    final title = row['title'];
    final url = Uri.tryParse(row['perma_url']?.toString() ?? '');
    if (id is! String ||
        id.isEmpty ||
        title is! String ||
        title.trim().isEmpty ||
        url == null ||
        url.scheme != 'https' ||
        url.host != 'www.jiosaavn.com' ||
        !url.path.startsWith('/song/')) {
      return null;
    }
    final info = row['more_info'];
    final artistMap = info is Map ? info['artistMap'] : null;
    final primary = artistMap is Map ? artistMap['primary_artists'] : null;
    final duration = info is Map ? int.tryParse('${info['duration']}') : null;
    return CatalogItem(
      source: source,
      externalId: id,
      title: _decode(title),
      artist: primary is List
          ? primary
                .whereType<Map>()
                .map((artist) => _decode(artist['name']?.toString() ?? ''))
                .where((name) => name.isNotEmpty)
                .join(', ')
          : '',
      album: info is Map ? _decode(info['album']?.toString() ?? '') : '',
      duration: duration == null || duration <= 0
          ? null
          : Duration(seconds: duration),
      variant: detectVariant(title),
      externalUrl: url,
      streamable: enablePlayback,
    );
  }

  String _decode(String text) => text
      .replaceAll('&quot;', '"')
      .replaceAll('&#039;', "'")
      .replaceAll('&amp;', '&');
}
