import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;
import 'package:pointycastle/export.dart';

import '../library/local_library.dart';
import 'provider_contracts.dart';
import 'recording_matcher.dart';

class SaavnCollection {
  const SaavnCollection({
    required this.id,
    required this.title,
    required this.kind,
    required this.page,
    this.artworkUrl,
    this.subtitle = '',
    this.song,
  });

  final String id;
  final String title;
  final String kind;
  final Uri page;
  final String? artworkUrl;
  final String subtitle;
  final CatalogItem? song;
}

/// Metadata and first-party song links from the search contract documented by
/// sagarithm/jiosaavn.
class JioSaavnMetadataProvider
    implements MetadataSearchProvider, PlaybackResolver, MediaDownloader {
  JioSaavnMetadataProvider({HttpClient Function()? clientFactory})
    : _clientFactory = clientFactory ?? (() => HttpClient());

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

  Future<Map<String, List<SaavnCollection>>> browseHome() async {
    const shelves = {
      'new_trending': 'Trending Now',
      'charts': 'Top Charts',
      'new_albums': 'New Releases',
      'top_playlists': 'Editorial Playlists',
    };
    final data = await _request({'__call': 'webapi.getLaunchData'});
    if (data is! Map) return const {};
    return {
      for (final shelf in shelves.entries)
        if (data[shelf.key] case final List rows)
          shelf.value: [
            for (final row in rows.whereType<Map>()) ?_collection(row),
          ].take(12).toList(growable: false),
    };
  }

  Future<Map<String, String>> covers(List<String> ids) async {
    final valid = ids
        .where((id) => RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(id))
        .take(20)
        .toSet();
    if (valid.isEmpty) return {};
    final data = await _request({
      '__call': 'song.getDetails',
      'pids': valid.join(','),
    });
    final rows = data is Map ? data['songs'] : null;
    return {
      if (rows is List)
        for (final row in rows.whereType<Map>())
          if (valid.contains(row['id']))
            row['id'] as String: ?_artwork(row['image']),
    };
  }

  Future<List<CatalogItem>> radio(String id) async {
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,32}$').hasMatch(id)) return const [];
    final station = await _request({
      '__call': 'webradio.createEntityStation',
      'ctx': 'android',
      'entity_id': jsonEncode([id]),
      'entity_type': 'queue',
      'pid': id,
    });
    final key = station is Map ? station['stationid'] : null;
    if (key is! String || key.isEmpty) return const [];
    final data = await _request({
      '__call': 'webradio.getSong',
      'ctx': 'android',
      'stationid': key,
      'k': '15',
    });
    if (data is! Map) return const [];
    final seen = {id};
    final songs = <CatalogItem>[];
    for (final entry in data.values.whereType<Map>()) {
      final row = entry['song'];
      if (row is! Map) continue;
      final song = _song(row);
      if (song != null && seen.add(song.externalId)) songs.add(song);
    }
    return songs;
  }

  static final _collectionId = RegExp(r'^\d{1,20}$');

  Future<List<SaavnCollection>> searchPlaylists(String query) async {
    final data = await _request({
      '__call': 'search.getPlaylistResults',
      'q': query,
      'p': '1',
      'n': '12',
    });
    final rows = data is Map ? data['results'] : null;
    if (rows is! List) throw const FormatException('Missing playlist results');
    final seen = <String>{};
    final playlists = <SaavnCollection>[];
    for (final row in rows.whereType<Map>()) {
      if (row['type'] != 'playlist') continue;
      final item = _collection(row);
      if (item != null &&
          _collectionId.hasMatch(item.id) &&
          seen.add(item.id)) {
        playlists.add(item);
      }
    }
    return playlists;
  }

  Future<List<CatalogItem>> collectionTracks(SaavnCollection collection) async {
    if (!_collectionId.hasMatch(collection.id)) return const [];
    final parameters = switch (collection.kind) {
      'playlist' => {'__call': 'playlist.getDetails', 'listid': collection.id},
      'album' => {
        '__call': 'content.getAlbumDetails',
        'albumid': collection.id,
      },
      _ => null,
    };
    if (parameters == null) return const [];
    final data = await _request(parameters);
    final rows = data is Map && data['id']?.toString() == collection.id
        ? data['list']
        : null;
    return rows is List
        ? [for (final row in rows.whereType<Map>()) ?_song(row)]
        : const [];
  }

  SaavnCollection? _collection(Map row) {
    final kind = row['type'];
    final id = row['id']?.toString() ?? '';
    final title = _decode(row['title']?.toString() ?? '').trim();
    final page = Uri.tryParse(row['perma_url']?.toString() ?? '');
    if (id.isEmpty ||
        title.isEmpty ||
        page == null ||
        page.scheme != 'https' ||
        page.host != 'www.jiosaavn.com' ||
        page.userInfo.isNotEmpty) {
      return null;
    }
    final song = kind == 'song' ? _song(row) : null;
    if (kind != 'playlist' && kind != 'album' && song == null) return null;
    return SaavnCollection(
      id: id,
      title: title,
      kind: kind as String,
      page: page,
      artworkUrl: _artwork(row['image']),
      subtitle: song?.artist ?? _decode(row['subtitle']?.toString() ?? ''),
      song: song,
    );
  }

  String? _artwork(Object? image) {
    final uri = Uri.tryParse(image?.toString() ?? '');
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        !uri.host.endsWith('.saavncdn.com')) {
      return null;
    }
    return uri.toString().replaceFirst(
      RegExp(r'-(50|150)x(50|150)\.jpg'),
      '-500x500.jpg',
    );
  }

  @override
  Future<ResolvedPlayback> resolvePlayback(CatalogItem item) =>
      _resolve(item, offline: false);

  bool _cacheable(dynamic rights) =>
      rights is Map &&
      rights['code'].toString() == '0' &&
      rights['cacheable'].toString() == 'true' &&
      rights['delete_cached_object'].toString() != 'true';

  Future<ResolvedPlayback> _resolve(
    CatalogItem item, {
    required bool offline,
  }) async {
    const unavailable = ResolvedPlayback(
      unavailableReason: 'JioSaavn audio is unavailable for this track.',
    );
    if (item.source != source ||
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
    if (rights is Map && rights['code']?.toString() != '0' ||
        offline && !_cacheable(rights)) {
      return unavailable;
    }
    final media = info['encrypted_media_url'];
    if (media is! String || media.length > 2048) return unavailable;
    final has320 = '${info['320kbps']}'.toLowerCase() == 'true';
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
      for (final candidate in [
        if (has320) raw.replaceAll('_96.mp4', '_320.mp4'),
        raw.replaceAll('_96.mp4', '_160.mp4'),
        raw,
        raw.replaceAll('_96.mp4', '_48.mp4'),
      ]) {
        final uri = Uri.tryParse(candidate);
        if (uri != null &&
            uri.scheme == 'https' &&
            uri.userInfo.isEmpty &&
            uri.port == 443 &&
            uri.host.endsWith('.saavncdn.com') &&
            const {
              '.mp4',
              '.m4a',
              '.aac',
            }.any(uri.path.toLowerCase().endsWith)) {
          return ResolvedPlayback(uri: uri);
        }
      }
    } on FormatException {
      return unavailable;
    } on ArgumentError {
      return unavailable;
    }
    return unavailable;
  }

  @override
  Future<ImportResult> downloadToLibrary(
    CatalogItem item,
    LocalLibrary library,
  ) async {
    final uri = (await _resolve(item, offline: true)).uri;
    if (uri == null) throw const FormatException('Offline copy unavailable.');
    final stage = await Directory.systemTemp.createTemp('saavn-');
    const limit = 256 * 1024 * 1024;
    final client = _clientFactory()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      if (response.statusCode != 200 || response.contentLength > limit) {
        throw const FormatException('Media unavailable.');
      }
      final aac = uri.path.endsWith('.aac');
      final file = File(p.join(stage.path, aac ? 'track.aac' : 'track.m4a'));
      var received = 0;
      await response
          .timeout(const Duration(seconds: 20))
          .map((bytes) {
            received += bytes.length;
            if (received > limit) {
              throw const FormatException('Media too large.');
            }
            return bytes;
          })
          .pipe(file.openWrite());
      final prefix = await file
          .openRead(0, 12)
          .expand((chunk) => chunk)
          .toList();
      if (prefix.length < 12 ||
          (response.contentLength >= 0 && received != response.contentLength) ||
          (aac
              ? prefix.first != 255 || prefix[1] & 0xf0 != 0xf0
              : String.fromCharCodes(prefix, 4, 8) != 'ftyp')) {
        throw const FormatException('Invalid audio response.');
      }
      final cover = _artwork(item.artworkUrl);
      return await library.importFiles(
        [XFile(file.path)],
        title: item.title,
        artist: item.artist,
        album: item.album,
        genre: item.genre,
        duration: item.duration,
        cover: cover,
      );
    } finally {
      client.close(force: true);
      await stage.delete(recursive: true);
    }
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
      error: data is! Map || data['results'] is! List
          ? 'JioSaavn search unavailable. Try again.'
          : null,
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
        url.userInfo.isNotEmpty ||
        (!url.path.startsWith('/song/') && !url.path.startsWith('/s/song/'))) {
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
      genre: (row['genre'] ?? (info is Map ? info['genre'] : null))?.toString(),
      variant: detectVariant(title),
      externalUrl: url,
      artworkUrl: _artwork(row['image']),
      streamable: true,
      downloadable: info is Map && _cacheable(info['rights']),
    );
  }

  String _decode(String text) => text
      .replaceAll('&quot;', '"')
      .replaceAll('&#039;', "'")
      .replaceAll('&amp;', '&');
}
