import '../library/local_library.dart';
import '../online/sync_models.dart';

enum ProviderSource {
  local('Offline library'),
  cloud('REVOLVIX cloud'),
  opensubsonic('OpenSubsonic'),
  audius('Audius'),
  internetArchive('Internet Archive'),
  itunes('iTunes preview'),
  musicbrainz('MusicBrainz'),
  youtube('YouTube'),
  jiosaavn('JioSaavn');

  const ProviderSource(this.label);
  final String label;
}

enum RecordingVariant {
  studio('Studio'),
  live('Live'),
  remix('Remix'),
  remaster('Remaster'),
  acoustic('Acoustic'),
  cover('Cover'),
  edit('Edit');

  const RecordingVariant(this.label);
  final String label;
}

class CatalogItem {
  const CatalogItem({
    required this.source,
    required this.externalId,
    required this.title,
    required this.artist,
    this.album = '',
    this.duration,
    this.artworkUrl,
    this.coverPath,
    this.isrc,
    this.mbid,
    this.sha256,
    this.variant = RecordingVariant.studio,
    this.streamable = false,
    this.downloadable = false,
    this.attributionLabel,
    this.externalUrl,
    this.fileExtension,
    this.streamUrl,
    this.qualityLabel,
    this.historyScope,
    this.genre,
  });

  factory CatalogItem.fromLocal(LocalTrack track) => CatalogItem(
    source: ProviderSource.local,
    externalId: track.id,
    title: track.title,
    artist: track.artist,
    album: track.album,
    duration: track.duration,
    coverPath: track.coverPath,
    sha256: track.id,
    streamable: true,
    genre: track.artist.isNotEmpty ? null : '', // Genre not available from local tags in current impl
  );

  factory CatalogItem.fromCloud(TrackMetadata meta) => CatalogItem(
    source: ProviderSource.cloud,
    externalId: meta.key,
    title: meta.title,
    artist: meta.artist,
    album: meta.album,
    duration: meta.durationMs == null
        ? null
        : Duration(milliseconds: meta.durationMs!),
    sha256: meta.key,
  );

  final ProviderSource source;
  final String externalId;
  final String title;
  final String artist;
  final String album;
  final Duration? duration;
  final String? artworkUrl;
  final String? coverPath;
  final String? isrc;
  final String? mbid;
  final String? sha256;
  final RecordingVariant variant;
  final bool streamable;
  final bool downloadable;
  final String? attributionLabel;
  final Uri? externalUrl;
  final String? fileExtension;
  final String? streamUrl;
  final String? qualityLabel;
  final String? historyScope;
  final String? genre;

  String get historyKey =>
      historyScope == null ? key : '${source.name}:$historyScope.$externalId';

  String get key => '${source.name}:$externalId';

  String get detail =>
      [artist, album].where((part) => part.isNotEmpty).join(' · ');
}

class SearchResults {
  const SearchResults({
    required this.source,
    required this.items,
    this.error,
    this.attribution,
  });

  final ProviderSource source;
  final List<CatalogItem> items;
  final String? error;
  final String? attribution;
}

class ResolvedPlayback {
  const ResolvedPlayback({
    this.uri,
    this.headers = const {},
    this.localTrack,
    this.accessDenied = false,
    this.unavailableReason,
  });

  final Uri? uri;
  final Map<String, String> headers;
  final LocalTrack? localTrack;
  final bool accessDenied;
  final String? unavailableReason;

  bool get isPlayable => uri != null || localTrack != null;
}

abstract interface class MetadataSearchProvider {
  ProviderSource get source;
  Future<SearchResults> search(String query, {int limit = 20});
}

abstract interface class PlaybackResolver {
  ProviderSource get source;
  Future<ResolvedPlayback> resolvePlayback(CatalogItem item);
}

abstract interface class MediaDownloader {
  ProviderSource get source;
  Future<ImportResult> downloadToLibrary(
    CatalogItem item,
    LocalLibrary library,
  );
}

class SyncedPlaylist {
  const SyncedPlaylist({
    required this.source,
    required this.externalId,
    required this.name,
    required this.snapshotId,
    required this.items,
  });

  final ProviderSource source;
  final String externalId;
  final String name;
  final String? snapshotId;
  final List<CatalogItem> items;
}

abstract interface class PlaylistSyncProvider {
  ProviderSource get source;
  Future<List<SyncedPlaylist>> fetchPlaylists({
    Map<String, String> knownSnapshots = const {},
  });
}
