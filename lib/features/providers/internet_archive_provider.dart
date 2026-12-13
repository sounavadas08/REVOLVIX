import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;

import '../library/local_library.dart';
import 'provider_contracts.dart';
import 'recording_matcher.dart';

class InternetArchiveProvider
    implements MetadataSearchProvider, PlaybackResolver, MediaDownloader {
  InternetArchiveProvider({HttpClient? client})
    : _client = client ?? HttpClient();

  final HttpClient _client;
  static const _timeout = Duration(seconds: 12);
  static const _userAgent = 'REVOLVIX/0.1.0 (https://revolvix.app)';

  static const _formatPriority = <String, int>{
    'flac': 100,
    'wav': 90,
    'm4a': 80,
    'aac': 75,
    'mp3': 70,
    'opus': 65,
    'ogg': 60,
  };

  @override
  ProviderSource get source => ProviderSource.internetArchive;

  @override
  Future<SearchResults> search(String query, {int limit = 12}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return SearchResults(source: source, items: const []);
    }
    final sanitized = trimmed
        .replaceAll(RegExp(r'["\\():]'), ' ')
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .join(' AND ');
    if (sanitized.isEmpty) {
      return SearchResults(source: source, items: const []);
    }
    final lucene =
        'mediatype:audio AND ($sanitized) AND -access-restricted-item:true';
    final uri = Uri.https('archive.org', '/advancedsearch.php', {
      'q': lucene,
      'fl[]': ['identifier', 'title', 'creator', 'format'],
      'rows': '${limit.clamp(1, 20)}',
      'output': 'json',
    });
    try {
      final request = await _client.getUrl(uri).timeout(_timeout);
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(_timeout);
      final raw = await response.transform(utf8.decoder).join().timeout(_timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return SearchResults(
          source: source,
          items: const [],
          error: 'Internet Archive search is temporarily unavailable.',
        );
      }
      final decoded = jsonDecode(raw);
      final resp = decoded is Map ? decoded['response'] : null;
      final docs = resp is Map ? resp['docs'] : null;
      if (docs is! List) {
        return SearchResults(source: source, items: const []);
      }
      final items = <CatalogItem>[];
      for (final doc in docs) {
        if (doc is! Map) continue;
        final id = doc['identifier']?.toString();
        final title = _readText(doc['title']);
        if (id == null || id.isEmpty || title.isEmpty) continue;
        final quality = _bestIndexedFormat(doc['format']);
        if (quality == null) continue;
        items.add(
          CatalogItem(
            source: source,
            externalId: id,
            title: title,
            artist: _readText(doc['creator']),
            artworkUrl: 'https://archive.org/services/img/$id',
            variant: detectVariant(title),
            streamable: true,
            downloadable: true,
            qualityLabel: quality.label,
            fileExtension: quality.extension,
            attributionLabel: 'Internet Archive',
            externalUrl: Uri.https('archive.org', '/details/$id'),
          ),
        );
      }
      return SearchResults(
        source: source,
        items: items,
        attribution: 'Open audio via Internet Archive',
      );
    } on TimeoutException {
      return SearchResults(
        source: source,
        items: const [],
        error: 'Internet Archive search timed out.',
      );
    } on Object {
      return SearchResults(
        source: source,
        items: const [],
        error: 'Could not reach Internet Archive.',
      );
    }
  }

  @override
  Future<ResolvedPlayback> resolvePlayback(CatalogItem item) async {
    final resolved = await _resolveBestFile(item.externalId);
    if (resolved == null) {
      return const ResolvedPlayback(
        unavailableReason:
            'No supported playable audio file was found in this archive item.',
      );
    }
    return ResolvedPlayback(uri: resolved.uri);
  }

  @override
  Future<ImportResult> downloadToLibrary(
    CatalogItem item,
    LocalLibrary library,
  ) async {
    final resolved = await _resolveBestFile(item.externalId);
    if (resolved == null) {
      throw const FormatException(
        'No supported audio file is available for download.',
      );
    }
    final stage = await Directory.systemTemp.createTemp('revolvix-ia-');
    try {
      final request = await _client.getUrl(resolved.uri).timeout(_timeout);
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      final response = await request.close().timeout(const Duration(minutes: 3));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw const HttpException('Could not download audio file.');
      }
      final safeTitle = item.title
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
          .trim();
      final name =
          '${safeTitle.isEmpty ? item.externalId : safeTitle}.${resolved.extension}';
      final file = File(p.join(stage.path, name));
      await response.cast<List<int>>().pipe(file.openWrite());
      return await library.importFiles([XFile(file.path, name: name)]);
    } finally {
      await stage.delete(recursive: true);
    }
  }

  Future<({Uri uri, String extension})?> _resolveBestFile(
    String identifier,
  ) async {
    final uri = Uri.https('archive.org', '/metadata/$identifier/files');
    try {
      final request = await _client.getUrl(uri).timeout(_timeout);
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(_timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      final raw = await response.transform(utf8.decoder).join().timeout(_timeout);
      final decoded = jsonDecode(raw);
      final files = decoded is Map ? decoded['result'] : null;
      if (files is! List) return null;

      String? bestName;
      String? bestExt;
      var bestScore = -1;
      var bestSize = -1;
      for (final entry in files) {
        if (entry is! Map) continue;
        final name = entry['name']?.toString();
        if (name == null || name.isEmpty) continue;
        final ext = p.extension(name).toLowerCase().replaceFirst('.', '');
        final priority = _formatPriority[ext];
        if (priority == null) continue;
        final size = int.tryParse(entry['size']?.toString() ?? '') ?? 0;
        if (priority > bestScore || (priority == bestScore && size > bestSize)) {
          bestScore = priority;
          bestSize = size;
          bestName = name;
          bestExt = ext;
        }
      }
      if (bestName == null || bestExt == null) return null;
      return (
        uri: Uri.https('archive.org', '/download/$identifier/$bestName'),
        extension: bestExt,
      );
    } on Object {
      return null;
    }
  }

  static ({String label, String extension})? _bestIndexedFormat(Object? raw) {
    final list = raw is List ? raw.map((e) => e.toString().toLowerCase()) : const <String>[];
    final joined = list.join(' ');
    if (joined.contains('flac')) return (label: 'FLAC', extension: 'flac');
    if (joined.contains('wave')) return (label: 'WAV', extension: 'wav');
    if (joined.contains('mp3')) return (label: 'MP3', extension: 'mp3');
    if (joined.contains('ogg')) return (label: 'Ogg', extension: 'ogg');
    return null;
  }

  static String _readText(Object? value) {
    if (value is String) return value.trim();
    if (value is List && value.isNotEmpty) return value.first.toString().trim();
    return '';
  }

  void close() => _client.close(force: true);
}
