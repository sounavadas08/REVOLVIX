import 'dart:async';

import 'package:flutter/foundation.dart';

import '../library/local_library.dart';
import '../online/library_sync.dart';
import 'audius_provider.dart';
import 'internet_archive_provider.dart';
import 'itunes_preview_provider.dart';
import 'jiosaavn_metadata_provider.dart';
import 'musicbrainz_provider.dart';
import 'opensubsonic_provider.dart';
import 'provider_contracts.dart';
import 'recording_matcher.dart';
import 'youtube_provider.dart';

enum SearchScope {
  all('All'),
  offline('Offline'),
  cloud('Cloud'),
  opensubsonic('Server'),
  catalog('Online catalog'),
  jiosaavn('JioSaavn'),
  playlists('Playlists'),
  youtube('YouTube');

  const SearchScope(this.label);
  final String label;
}

class OnlineSearchController extends ChangeNotifier {
  OnlineSearchController({
    AudiusProvider? audius,
    InternetArchiveProvider? internetArchive,
    ItunesPreviewProvider? itunes,
    MusicBrainzProvider? musicBrainz,
    YouTubeProvider? youtube,
    JioSaavnMetadataProvider? jiosaavn,
    OpenSubsonicStore? serverStore,
    OpenSubsonicProvider Function(OpenSubsonicConfig config)?
    openSubsonicBuilder,
  }) : _audius = audius ?? AudiusProvider(),
       _internetArchive = internetArchive ?? InternetArchiveProvider(),
       _itunes = itunes ?? ItunesPreviewProvider(),
       _musicBrainz = musicBrainz ?? MusicBrainzProvider(),
       _youtube = youtube ?? YouTubeProvider(),
       _jiosaavn = jiosaavn ?? JioSaavnMetadataProvider(),
       _serverStore = serverStore ?? OpenSubsonicStore(),
       _openSubsonicBuilder =
           openSubsonicBuilder ?? ((config) => OpenSubsonicProvider(config));

  Future<Map<String, List<SaavnCollection>>> browseHome() =>
      _jiosaavn.browseHome();
  Future<List<CatalogItem>> collectionTracks(SaavnCollection collection) =>
      _jiosaavn.collectionTracks(collection);

  final _covers = <String, String>{};

  String? historyCover(String key) {
    if (key.startsWith('youtube:')) {
      final id = key.substring('youtube:'.length);
      if (RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id)) {
        return 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
      }
    }
    return key.startsWith('jiosaavn:')
        ? _covers[key.substring('jiosaavn:'.length)]
        : null;
  }

  Future<Map<String, String>> covers(List<String> ids) async {
    final result = await _jiosaavn.covers(ids);
    _covers.addAll(result);
    return result;
  }

  Future<List<CatalogItem>> radio(String id) => _jiosaavn.radio(id);

  Future<SearchResults> searchSaavn(String query) => _jiosaavn.search(query);
  final JioSaavnMetadataProvider _jiosaavn;
  final AudiusProvider _audius;
  final InternetArchiveProvider _internetArchive;
  final ItunesPreviewProvider _itunes;
  final MusicBrainzProvider _musicBrainz;
  final YouTubeProvider _youtube;
  final OpenSubsonicStore _serverStore;
  final OpenSubsonicProvider Function(OpenSubsonicConfig config)
  _openSubsonicBuilder;

  OpenSubsonicProvider? _openSubsonic;
  bool _serverBusy = false;
  bool _searching = false;
  bool _disposed = false;
  int _generation = 0;
  String _lastOnlineQuery = '';
  String? _serverError;
  String? _onlineError;
  String? _attribution;
  String? _correctedQuery;
  List<CatalogItem> _onlineItems = const [];
  List<SaavnCollection> _playlists = const [];
  List<SaavnCollection> get playlists => _playlists;
  final Set<String> _downloading = {};

  OpenSubsonicProvider? get openSubsonic => _openSubsonic;
  bool get serverConnected => _openSubsonic != null;
  bool get serverBusy => _serverBusy;
  bool get searching => _searching;
  String? get serverError => _serverError;
  String? get onlineError => _onlineError;
  String? get attribution => _attribution;
  String? get correctedQuery => _correctedQuery;
  String get lastOnlineQuery => _lastOnlineQuery;
  List<CatalogItem> get onlineItems => _onlineItems;
  bool isDownloading(CatalogItem item) => _downloading.contains(item.key);

  Future<void> loadSavedServer() async {
    try {
      final saved = await _serverStore.load();
      if (saved == null || _disposed) return;
      final provider = _openSubsonicBuilder(saved);
      await provider.verifyConnection();
      if (_disposed) {
        provider.close();
        return;
      }
      _openSubsonic?.close();
      _openSubsonic = provider;
      notifyListeners();
    } on Object {
      // Saved credentials remain intact; user can re-verify when online.
    }
  }

  Future<bool> connectOpenSubsonic(OpenSubsonicConfig config) async {
    if (_serverBusy || _disposed) return false;
    _serverBusy = true;
    _serverError = null;
    notifyListeners();
    final candidate = _openSubsonicBuilder(config);
    try {
      await candidate.verifyConnection();
      await _serverStore.save(config);
      if (_disposed) {
        candidate.close();
        return false;
      }
      _openSubsonic?.close();
      _openSubsonic = candidate;
      return true;
    } on OpenSubsonicException catch (error) {
      candidate.close();
      _serverError = error.message;
      return false;
    } on Object {
      candidate.close();
      _serverError = 'Could not connect to the OpenSubsonic server.';
      return false;
    } finally {
      _serverBusy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> disconnectOpenSubsonic() async {
    if (_serverBusy || _disposed) return;
    _serverBusy = true;
    notifyListeners();
    try {
      _openSubsonic?.close();
      _openSubsonic = null;
      _serverError = null;
      await _serverStore.clear();
    } finally {
      _serverBusy = false;
      if (!_disposed) notifyListeners();
    }
  }

  List<CatalogItem> searchCloud(
    String query,
    LibrarySync? sync,
    List<LocalTrack> localTracks,
  ) {
    if (sync == null || !sync.active) return const [];
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final words = trimmed.toLowerCase().split(RegExp(r'\s+'));
    final localIds = localTracks.map((track) => track.id).toSet();
    final scored = <({CatalogItem item, double score})>[];
    final seen = <String>{};
    void addIfMatch(CatalogItem item) {
      if (seen.contains(item.externalId) ||
          localIds.contains(item.externalId)) {
        return;
      }
      final labels = '${item.title} ${item.artist} ${item.album}'.toLowerCase();
      final exact = words.every(labels.contains);
      final score = scoreTrackQuery(
        trimmed,
        title: item.title,
        artist: item.artist,
        album: item.album,
      );
      if (exact || score >= 0.56) {
        seen.add(item.externalId);
        scored.add((item: item, score: exact ? 1.0 + score : score));
      }
    }

    if (sync.resumeOffer case final resume?) {
      addIfMatch(CatalogItem.fromCloud(resume.track));
    }
    for (final fav in sync.favorites) {
      addIfMatch(CatalogItem.fromCloud(fav));
    }
    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.map((entry) => entry.item).toList(growable: false);
  }

  void clearOnline() {
    _generation++;
    _lastOnlineQuery = '';
    _playlists = const [];
    _onlineItems = const [];
    _onlineError = null;
    _attribution = null;
    _correctedQuery = null;
    _searching = false;
    notifyListeners();
  }

  Future<void> searchOnline(
    String query, {
    SearchScope scope = SearchScope.all,
    CatalogItem? recording,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      clearOnline();
      return;
    }
    if (scope == SearchScope.offline || scope == SearchScope.cloud) {
      return;
    }
    final generation = ++_generation;
    _lastOnlineQuery = trimmed;
    _playlists = const [];
    _onlineItems = const [];
    _attribution = null;
    _searching = true;
    _onlineError = null;
    _correctedQuery = null;
    notifyListeners();

    final providers = <MetadataSearchProvider>[
      if (scope == SearchScope.youtube) _youtube,
      if (scope == SearchScope.jiosaavn) _jiosaavn,
      if ((scope == SearchScope.all || scope == SearchScope.opensubsonic) &&
          _openSubsonic != null)
        _openSubsonic!,
      if (scope == SearchScope.all || scope == SearchScope.catalog) ...[
        _jiosaavn,
        _youtube,
        _audius,
        _internetArchive,
      ],
    ];
    final playlistsOnly = scope == SearchScope.playlists;
    if (providers.isEmpty && !playlistsOnly) {
      _searching = false;
      _onlineItems = const [];
      _onlineError = scope == SearchScope.opensubsonic
          ? 'Connect an OpenSubsonic server in Settings first.'
          : null;
      notifyListeners();
      return;
    }

    var effectiveQuery = trimmed;
    var merged = <CatalogItem>[];
    final errors = <String>[];
    final attributions = <String>{};

    List<CatalogItem> rankResults() {
      final ranked = _rankAndDedupe(trimmed, effectiveQuery, merged);
      if (recording == null || scope != SearchScope.youtube) return ranked;
      final exact = ranked
          .where(
            (candidate) =>
                candidate.duration != null &&
                recording.duration != null &&
                sameCatalogRecording(recording, candidate),
          )
          .toList();
      return exact.isEmpty ? ranked : exact;
    }

    Future<void> runBatch(String term) async {
      await Future.wait(
        providers.map((provider) async {
          SearchResults result;
          try {
            result = await provider
                .search(term)
                .timeout(Duration(seconds: provider == _youtube ? 28 : 12));
          } on Exception {
            errors.add("${provider.source.label} search failed. Try again.");
            return;
          }
          if (_disposed || generation != _generation) return;
          merged.addAll(result.items);
          if (result.error != null) errors.add(result.error!);
          if (result.attribution != null && result.items.isNotEmpty) {
            attributions.add(result.attribution!);
          }
          _onlineItems = rankResults();
          notifyListeners();
        }),
      );
    }

    Future<void> loadPlaylists() async {
      try {
        final results = await _jiosaavn.searchPlaylists(trimmed);
        if (_disposed || generation != _generation) return;
        _playlists = results;
        notifyListeners();
      } on Exception {
        errors.add('JioSaavn playlist search unavailable. Try again.');
      }
    }

    await Future.wait([
      if (playlistsOnly || providers.contains(_jiosaavn)) loadPlaylists(),
      if (!playlistsOnly) runBatch(trimmed),
    ]);
    if (_disposed || generation != _generation) return;

    final topScore = _topTextScore(trimmed, merged);
    if ((merged.isEmpty || topScore < 0.62) &&
        (scope == SearchScope.all || scope == SearchScope.catalog)) {
      final suggestion = await _suggestCorrection(trimmed, generation);
      if (_disposed || generation != _generation) return;
      if (suggestion != null &&
          normalizeTrackText(suggestion) != normalizeTrackText(trimmed)) {
        effectiveQuery = suggestion;
        _correctedQuery = suggestion;
        await runBatch(suggestion);
        if (_disposed || generation != _generation) return;
      }
    }

    if (merged.isEmpty &&
        (scope == SearchScope.all || scope == SearchScope.catalog)) {
      final fallback = await _musicBrainz.search(trimmed, fuzzy: true);
      if (_disposed || generation != _generation) return;
      merged.addAll(fallback.items);
      if (fallback.error != null) errors.add(fallback.error!);
      if (fallback.attribution != null && fallback.items.isNotEmpty) {
        attributions.add(fallback.attribution!);
      }
    }

    final ranked = rankResults();
    _onlineItems = ranked;
    _onlineError = ranked.isEmpty && _playlists.isEmpty && errors.isNotEmpty
        ? errors.first
        : null;
    _attribution = attributions.isEmpty ? null : attributions.join(' · ');
    _searching = false;
    notifyListeners();
  }

  double _topTextScore(String query, List<CatalogItem> items) {
    var best = 0.0;
    for (final item in items) {
      final score = scoreTrackQuery(
        query,
        title: item.title,
        artist: item.artist,
        album: item.album,
      );
      if (score > best) best = score;
    }
    return best;
  }

  Future<String?> _suggestCorrection(String query, int generation) async {
    final fallbacks = querySpellingFallbacks(query);
    if (fallbacks.isNotEmpty) return fallbacks.first;
    final fuzzy = await _musicBrainz.search(query, limit: 5, fuzzy: true);
    if (_disposed || generation != _generation || fuzzy.items.isEmpty) {
      return null;
    }
    CatalogItem? best;
    var bestScore = 0.0;
    for (final item in fuzzy.items) {
      final score = scoreTrackQuery(
        query,
        title: item.title,
        artist: item.artist,
      );
      if (score > bestScore) {
        bestScore = score;
        best = item;
      }
    }
    if (best == null || bestScore < 0.55) return null;
    return best.artist.isEmpty ? best.title : '${best.title} ${best.artist}';
  }

  List<CatalogItem> _rankAndDedupe(
    String rawQuery,
    String effectiveQuery,
    List<CatalogItem> items,
  ) {
    final deduped = <String, ({CatalogItem item, double score})>{};
    for (final item in items) {
      if (item.source == ProviderSource.itunes) continue;
      final rawScore = scoreCatalogRelevance(rawQuery, item);
      final correctedScore = rawQuery == effectiveQuery
          ? rawScore
          : scoreCatalogRelevance(effectiveQuery, item);
      final score = rawScore > correctedScore ? rawScore : correctedScore;
      final existing = deduped[item.key];
      if (existing == null || score > existing.score) {
        deduped[item.key] = (item: item, score: score);
      }
    }
    // Keep a catalog's order when its candidates have the same relevance.
    final sorted = deduped.values.indexed.toList()
      ..sort((a, b) {
        final scoreOrder = b.$2.score.compareTo(a.$2.score);
        return scoreOrder == 0 ? a.$1.compareTo(b.$1) : scoreOrder;
      });
    if (sorted.isEmpty) return const [];
    final hasStrongMatch = sorted.first.$2.score >= 0.62;
    return sorted
        .where((entry) => !hasStrongMatch || entry.$2.score >= 0.30)
        .map((entry) => entry.$2.item)
        .toList(growable: false);
  }

  Future<CatalogItem?> findHistoryItem(
    String key,
    String title,
    String artist,
  ) async {
    if (key.startsWith('youtube:') || key.startsWith('jiosaavn:')) {
      final id = key.substring(key.indexOf(':') + 1);
      if (key.startsWith('jiosaavn:') && historyCover(key) == null) {
        await covers([id])
            .timeout(const Duration(seconds: 2), onTimeout: () => {});
      }
      return CatalogItem(
        source: key.startsWith('youtube:')
            ? ProviderSource.youtube
            : ProviderSource.jiosaavn,
        downloadable: true,
        externalId: id,
        artworkUrl: historyCover(key),
        title: title,
        artist: artist,
        streamable: true,
      );
    }
    final providers = <MetadataSearchProvider>[
      ?_openSubsonic,
      _audius,
      _internetArchive,
    ];
    for (final provider in providers) {
      if (!key.startsWith('${provider.source.name}:')) continue;
      final result = await provider.search('$title $artist'.trim());
      return result.items.where((item) => item.historyKey == key).firstOrNull;
    }
    return null;
  }

  Future<ResolvedPlayback> resolveItem(
    CatalogItem item,
    List<LocalTrack> localTracks,
  ) async {
    final match = findBestLocalMatch(item, localTracks);
    if (match.track case final local?
        when match.confidence == MatchConfidence.exact ||
            match.confidence == MatchConfidence.high) {
      return ResolvedPlayback(localTrack: local);
    }
    if (item.source == ProviderSource.jiosaavn) return _resolveProvider(item);
    if (!item.streamable && item.artist.trim().isNotEmpty) {
      final sources = <MetadataSearchProvider>[
        ?_openSubsonic,
        _jiosaavn,
        _youtube,
        _audius,
        _internetArchive,
      ];
      final batches = await Future.wait(
        sources.map((source) => source.search('${item.title} ${item.artist}')),
      );
      if (!_disposed) {
        for (final batch in batches) {
          for (final candidate in batch.items) {
            if (!candidate.streamable ||
                !sameCatalogRecording(item, candidate)) {
              continue;
            }
            final resolved = await _resolveProvider(candidate);
            if (resolved.isPlayable) return resolved;
          }
        }
      }
    }
    final result = await _resolveProvider(item);
    if (!result.accessDenied ||
        item.source != ProviderSource.youtube ||
        _disposed) {
      return result;
    }
    for (final candidate in _onlineItems) {
      if (candidate.source != ProviderSource.youtube &&
          candidate.source != ProviderSource.itunes &&
          candidate.streamable &&
          sameCatalogRecording(item, candidate)) {
        final alternate = await _resolveProvider(candidate);
        if (alternate.isPlayable) return alternate;
      }
    }
    return result;
  }

  Future<ResolvedPlayback> _resolveProvider(CatalogItem item) {
    return switch (item.source) {
      ProviderSource.opensubsonic when _openSubsonic != null =>
        _openSubsonic!.resolvePlayback(item),
      ProviderSource.audius => _audius.resolvePlayback(item),
      ProviderSource.internetArchive => _internetArchive.resolvePlayback(item),
      ProviderSource.itunes => _itunes.resolvePlayback(item),
      ProviderSource.youtube => _youtube.resolvePlayback(item),
      ProviderSource.jiosaavn => _jiosaavn.resolvePlayback(item),
      _ => Future.value(
        const ResolvedPlayback(
          unavailableReason: 'Import this recording or find it on a connected music server to play it.',
        ),
      ),
    };
  }

  Future<ImportResult?> downloadItem(
    CatalogItem item,
    LocalLibrary library,
  ) async {
    final MediaDownloader? downloader = switch (item.source) {
      ProviderSource.opensubsonic => _openSubsonic,
      ProviderSource.internetArchive => _internetArchive,
      ProviderSource.youtube => _youtube,
      ProviderSource.jiosaavn => _jiosaavn,
      _ => null,
    };
    if (downloader == null || _downloading.contains(item.key)) return null;
    _downloading.add(item.key);
    notifyListeners();
    try {
      return await downloader.downloadToLibrary(item, library);
    } finally {
      _downloading.remove(item.key);
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _youtube.close();
    _audius.close();
    _internetArchive.close();
    _itunes.close();
    _musicBrainz.close();
    _openSubsonic?.close();
    super.dispose();
  }
}
