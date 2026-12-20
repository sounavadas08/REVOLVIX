import 'dart:io';

import '../library/local_library.dart';
import '../providers/online_search_controller.dart';
import '../providers/provider_contracts.dart';
import 'playback_controller.dart';

class SongRadio {
  SongRadio(this.library, this.catalog);
  final LocalLibrary library;
  final OnlineSearchController catalog;

  Future<List<QueueEntry>> mix(QueueEntry seed, Set<String> excluded) async {
    final local = library.tracks();
    final genre = switch (seed) {
      LocalQueueEntry(:final track) => track.genre,
      RemoteQueueEntry(:final item) => item.genre,
    }?.trim().toLowerCase();
    final artist = seed.artist.split(',').first.trim();
    final candidates =
        local
            .where(
              (t) =>
                  !excluded.contains(t.id) &&
                  (genre != null && genre.isNotEmpty
                      ? t.genre?.trim().toLowerCase() == genre
                      : artist.isNotEmpty &&
                            t.artist.toLowerCase() == artist.toLowerCase()),
            )
            .toList()
          ..shuffle();
    final result = <QueueEntry>[];
    if (seed is LocalQueueEntry) {
      for (final t in candidates) {
        if (await File(t.path).exists()) result.add(LocalQueueEntry(t));
        if (result.length == 6) break;
      }
      if (result.isNotEmpty) return result;
    }
    final related =
        seed is RemoteQueueEntry && seed.item.source == ProviderSource.jiosaavn
        ? [...await catalog.radio(seed.item.externalId)]
        : <CatalogItem>[];
    final term = genre?.isNotEmpty == true ? genre! : artist;
    if (related.isEmpty && term.isNotEmpty) {
      related.addAll((await catalog.searchSaavn(term)).items);
    }
    final names = {seed.title.trim().toLowerCase()};
    final songs =
        related
            .where(
              (s) =>
                  !excluded.contains(s.key) &&
                  names.add(s.title.trim().toLowerCase()),
            )
            .toList()
          ..shuffle();
    for (var i = 0; i < songs.length && i < 8 && result.isEmpty; i += 4) {
      final entries = await Future.wait(
        songs.skip(i).take(4).map((song) async {
          try {
            final resolved = await catalog.resolveItem(song, local);
            if (resolved.localTrack case final track?) {
              return LocalQueueEntry(track);
            }
            if (resolved.isPlayable && resolved.uri != null) {
              return RemoteQueueEntry(song, resolved);
            }
          } on Exception {
            return null;
          }
          return null;
        }),
      );
      final seen = {...excluded};
      result.addAll(
        entries.whereType<QueueEntry>().where((entry) => seen.add(entry.id)),
      );
    }
    return result;
  }
}
