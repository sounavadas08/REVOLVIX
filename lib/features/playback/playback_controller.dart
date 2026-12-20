import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import '../library/local_library.dart';
import '../providers/provider_contracts.dart';
import '../online/sync_models.dart';

/// One playable slot in the playback queue: either an imported local file or a
/// resolved online track.
sealed class QueueEntry {
  const QueueEntry();

  String get id;
  String get title;
  String get artist;
  String get subtitle;
  String? get coverPath;
  String? get coverUrl;
  String get formatLabel;
  Duration? get duration;
  AudioSource get source;
}

class LocalQueueEntry extends QueueEntry {
  const LocalQueueEntry(this.track);

  final LocalTrack track;

  @override
  String get id => track.id;

  @override
  String get title => track.title;

  @override
  String get artist => track.artist;

  @override
  String get subtitle => track.detail;

  @override
  String? get coverPath => track.coverPath;

  @override
  String? get coverUrl => null;

  @override
  String get formatLabel => track.formatLabel;

  @override
  Duration? get duration => track.duration;

  @override
  AudioSource get source {
    final art = track.coverPath;
    return AudioSource.file(
      track.path,
      tag: MediaItem(
        id: track.id,
        title: track.title,
        artist: track.artist.isEmpty ? null : track.artist,
        album: track.album.isEmpty ? null : track.album,
        duration: track.duration,
        artUri: art == null ? null : Uri.file(art),
      ),
    );
  }
}

class RemoteQueueEntry extends QueueEntry {
  const RemoteQueueEntry(this.item, this.resolved);

  final CatalogItem item;
  final ResolvedPlayback resolved;

  @override
  String get id => item.key;

  @override
  String get title => item.title;

  @override
  String get artist => item.artist;

  @override
  String get subtitle => item.detail;

  @override
  String? get coverPath => null;

  @override
  String? get coverUrl => item.artworkUrl;

  @override
  String get formatLabel => item.qualityLabel ?? item.source.label;

  @override
  Duration? get duration => item.duration;

  @override
  AudioSource get source {
    final uri = resolved.uri;
    if (uri == null) {
      throw StateError('Remote queue entries require a resolved stream URI.');
    }
    return AudioSource.uri(
      uri,
      headers: resolved.headers.isEmpty ? null : resolved.headers,
      tag: MediaItem(
        id: item.key,
        title: item.title,
        artist: item.artist.isEmpty ? null : item.artist,
        album: item.album.isEmpty ? null : item.album,
        duration: item.duration,
        artUri: item.artworkUrl == null ? null : Uri.tryParse(item.artworkUrl!),
      ),
    );
  }
}

class PlaybackController extends ChangeNotifier {
  PlaybackController(this.library, {AudioPlayer? player})
    // Send headers through the native player, avoiding a cleartext loopback proxy on Android.
    : player = player ?? AudioPlayer(useProxyForRequestHeaders: false) {
    _lastPlaying = this.player.playing;
    _lastProcessingState = this.player.processingState;
    _lastIndex = this.player.currentIndex;
    _lastDuration = this.player.duration;
    _lastShuffle = this.player.shuffleModeEnabled;
    _lastLoop = this.player.loopMode;
    _subscriptions = [
      this.player.playerStateStream.listen((state) {
        if (state.playing && !_busy) _restoring = false;
        final changed =
            state.playing != _lastPlaying ||
            state.processingState != _lastProcessingState;
        final ended =
            state.processingState == ProcessingState.completed &&
            _lastProcessingState != ProcessingState.completed;
        _lastPlaying = state.playing;
        _lastProcessingState = state.processingState;
        if (state.processingState == ProcessingState.completed ||
            !state.playing) {
          if (!_busy) _writePosition();
        }
        if (changed) notifyListeners();
        if (ended && !_busy && !_restoring && autoplayRadio) {
          unawaited(startRadio(automatic: true));
        }
      }),
      this.player.currentIndexStream.listen((i) {
        final changed = i != _lastIndex;
        _lastIndex = i;
        if (i != null) _pending = null;
        if (!_busy) _writePosition();
        if (changed) notifyListeners();
      }),
      this.player.durationStream.listen((d) {
        if (d == _lastDuration) return;
        _lastDuration = d;
        notifyListeners();
      }),
      this.player.shuffleModeEnabledStream.listen((s) {
        if (s == _lastShuffle) return;
        _lastShuffle = s;
        notifyListeners();
      }),
      this.player.loopModeStream.listen((m) {
        if (m == _lastLoop) return;
        _lastLoop = m;
        notifyListeners();
      }),
      this.player.errorStream.listen((_) => _fail()),
    ];
    _checkpoint = Timer.periodic(const Duration(seconds: 5), (_) {
      if (playing) _writePosition();
    });
  }

  Future<List<QueueEntry>> Function(QueueEntry, Set<String>)? radioSource;
  bool get autoplayRadio => library.setting('autoplay-radio') != 'off';
  bool _radioLoading = false;
  bool get radioLoading => _radioLoading;
  final _recentRadio = <String>[];

  Future<bool> startRadio({bool automatic = false}) async {
    final seed = _currentEntry;
    final source = radioSource;
    if (_disposed ||
        _busy ||
        _switchingProfile ||
        _radioLoading ||
        seed == null ||
        source == null ||
        _loadingPlaylistId != null) {
      return false;
    }
    bool eligible() =>
        !automatic ||
        (autoplayRadio &&
            !hasNext &&
            player.loopMode == LoopMode.off &&
            player.processingState == ProcessingState.completed);
    if (!eligible()) return false;
    final request = ++_playlistRequest;
    final length = _queue.length;
    _radioLoading = true;
    notifyListeners();
    try {
      final mix = await source(seed, {
        ..._recentRadio,
        ..._queue.map((e) => e.id),
      });
      if (_disposed ||
          _switchingProfile ||
          _busy ||
          request != _playlistRequest ||
          seed != _currentEntry ||
          length != _queue.length ||
          !eligible() ||
          mix.isEmpty) {
        return false;
      }
      _recentRadio.addAll(_queue.map((e) => e.id));
      if (_recentRadio.length > 30) {
        _recentRadio.removeRange(0, _recentRadio.length - 30);
      }
      await playQueue(mix, 0, playlistId: 'radio:${seed.id}');
      return error == null;
    } on Exception {
      return false;
    } finally {
      _radioLoading = false;
      if (!_disposed) notifyListeners();
    }
  }

  late bool _lastPlaying;
  late ProcessingState _lastProcessingState;
  int? _lastIndex;
  Duration? _lastDuration;
  late bool _lastShuffle;
  late LoopMode _lastLoop;

  final LocalLibrary library;
  final AudioPlayer player;
  void Function(TrackMetadata, Duration)? onCheckpoint;
  (String, int)? _lastCheckpoint;
  bool _switchingProfile = false;
  bool _restoring = false;
  Completer<void>? _commandDone;
  Future<void> _reset = Future.value();

  Future<void> resetProfile() {
    _switchingProfile = true;
    _recentRadio.clear();
    _playlistRequest++;
    _loadingPlaylistId = null;
    onCheckpoint = null;
    _reset = _reset.then((_) async {
      await _commandDone?.future;
      if (_disposed) return;
      try {
        if (hasTrack) {
          await player.stop();
          await player.clearAudioSources();
        }
      } on Exception {
        _fail();
      } finally {
        _playlistRequest++;
        _loadingPlaylistId = null;
        _activePlaylistId = null;
        _queue = [];
        _pending = null;
        _lastCheckpoint = null;
        _sleepTimer?.cancel();
        _sleepTick?.cancel();
        _sleepDeadline = null;
        _switchingProfile = false;
        if (!_disposed) notifyListeners();
      }
    });
    return _reset;
  }

  void checkpoint() => _writePosition();

  Future<void> pauseForSignOut() async {
    await _commandDone?.future;
    if (_disposed || !hasTrack) return;
    if (playing) await player.pause();
    checkpoint();
  }

  late final List<StreamSubscription<Object?>> _subscriptions;
  late final Timer _checkpoint;
  Timer? _sleepTimer;
  Timer? _sleepTick;
  DateTime? _sleepDeadline;
  List<QueueEntry> _queue = [];
  String? _activePlaylistId;
  String? get activePlaylistId => _activePlaylistId;
  String? _loadingPlaylistId;
  String? get loadingPlaylistId => _loadingPlaylistId;
  int _playlistRequest = 0;

  /// Entry loaded or being loaded while `player.currentIndex` does not yet
  /// reflect the new playlist (transitions, stops, restore).
  QueueEntry? _pending;
  bool _busy = false;
  bool _disposed = false;
  String? error;

  List<QueueEntry> get queue => List.unmodifiable(_queue);
  int? get index => player.currentIndex;
  QueueEntry? get _currentEntry {
    final i = player.currentIndex;
    if (i != null && i >= 0 && i < _queue.length) return _queue[i];
    return _pending;
  }

  LocalTrack? get current => switch (_currentEntry) {
    LocalQueueEntry(:final track) => track,
    _ => null,
  };

  CatalogItem? get remoteCurrent => switch (_currentEntry) {
    RemoteQueueEntry(:final item) => item,
    _ => null,
  };

  bool get hasTrack => _currentEntry != null;
  String? get activeId => _currentEntry?.id;
  String? get activeTitle => _currentEntry?.title;
  String? get activeArtist => _currentEntry?.artist;
  String get activeSubtitle => _currentEntry?.subtitle ?? '';
  String? get activeCoverPath => _currentEntry?.coverPath;
  String? get activeCoverUrl => _currentEntry?.coverUrl;
  String get activeFormatLabel => _currentEntry?.formatLabel ?? 'Standard';

  bool get hasPrevious => player.hasPrevious;
  bool get hasNext => player.hasNext;
  Duration? get sleepRemaining {
    final deadline = _sleepDeadline;
    if (deadline == null) return null;
    final left = deadline.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  bool get busy => _busy;
  bool get playing =>
      player.playing && player.processingState != ProcessingState.completed;
  Duration? get duration => player.duration ?? _currentEntry?.duration;

  void setSleepTimer(Duration? duration) {
    _sleepTimer?.cancel();
    _sleepTick?.cancel();
    _sleepTimer = null;
    _sleepTick = null;
    if (duration == null || duration <= Duration.zero) {
      _sleepDeadline = null;
      notifyListeners();
      return;
    }
    _sleepDeadline = DateTime.now().add(duration);
    _sleepTimer = Timer(duration, () async {
      _sleepDeadline = null;
      if (_radioLoading) _playlistRequest++;
      _sleepTick?.cancel();
      _sleepTick = null;
      if (!_disposed && playing) {
        await player.pause();
        _writePosition();
      }
      if (!_disposed) notifyListeners();
    });
    _sleepTick = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!_disposed) notifyListeners();
    });
    notifyListeners();
  }

  Future<void> playTracks(
    List<LocalTrack> tracks,
    int start, {
    Duration position = Duration.zero,
    bool autoplay = true,
    String? playlistId,
  }) => playQueue(
    [for (final track in tracks) LocalQueueEntry(track)],
    start,
    position: position,
    autoplay: autoplay,
    playlistId: playlistId,
  );

  Future<void> playQueue(
    List<QueueEntry> entries,
    int start, {
    Duration position = Duration.zero,
    bool autoplay = true,
    String? playlistId,
  }) async {
    _playlistRequest++;
    _loadingPlaylistId = null;
    if (_busy ||
        _disposed ||
        _switchingProfile ||
        start < 0 ||
        start >= entries.length) {
      return;
    }
    await _command(() async {
      _writePosition();
      final selected = entries[start];
      if (selected is LocalQueueEntry &&
          !await File(selected.track.path).exists()) {
        error = 'This file is missing. Import it again to restore playback.';
        return;
      }
      await player.pause();
      _restoring = !autoplay;
      _queue = List.of(entries);
      _activePlaylistId = playlistId;
      _pending = _queue[start];
      if (playlistId != null) await player.setShuffleModeEnabled(false);
      await player.setAudioSources(
        _queue.map((entry) => entry.source).toList(),
        initialIndex: start,
        initialPosition: position,
      );
      if (autoplay) {
        _writePosition();
        _play();
      }
    });
  }

  /// Resolve a collection with bounded concurrency, preserving its order.
  /// A newer playback request invalidates this work before it can replace a queue.
  Future<int> playCatalogPlaylist(
    List<CatalogItem> items,
    int start, {
    required String playlistId,
    required Future<ResolvedPlayback> Function(CatalogItem) resolve,
  }) async {
    if (_disposed ||
        _busy ||
        _switchingProfile ||
        start < 0 ||
        start >= items.length) {
      return 0;
    }
    final request = ++_playlistRequest;
    _loadingPlaylistId = playlistId;
    notifyListeners();
    final entries = List<QueueEntry?>.filled(items.length, null);
    Future<void> load(int i) async {
      try {
        final result = await resolve(items[i]);
        if (result.localTrack case final local?) {
          entries[i] = LocalQueueEntry(local);
        } else if (result.isPlayable && result.uri != null) {
          entries[i] = RemoteQueueEntry(items[i], result);
        }
      } on Exception {
        /* Unavailable neighbors are omitted, in order. */
      }
    }

    try {
      await load(start);
      if (_disposed || request != _playlistRequest) return 0;
      if (entries[start] == null) {
        error = 'This playlist song is unavailable. Choose another song.';
        return 0;
      }
      var next = 0;
      Future<void> worker() async {
        while (!_disposed &&
            request == _playlistRequest &&
            next < items.length) {
          final i = next++;
          if (i != start) await load(i);
        }
      }

      await Future.wait(List.generate(4, (_) => worker()));
      if (_disposed || request != _playlistRequest) return 0;
      final playable = entries.whereType<QueueEntry>().toList();
      final selectedIndex = entries.take(start).whereType<QueueEntry>().length;
      await playQueue(playable, selectedIndex, playlistId: playlistId);
      return items.length - playable.length;
    } finally {
      if (!_disposed &&
          (request == _playlistRequest || _loadingPlaylistId == null)) {
        _loadingPlaylistId = null;
        notifyListeners();
      }
    }
  }

  Future<void> playNext(LocalTrack track) async {
    if (_queue.isEmpty) {
      await playTracks([track], 0);
      return;
    }
    await _command(() async {
      if (!await File(track.path).exists()) {
        error = 'This file is missing. Import it again to restore playback.';
        return;
      }
      final insertAt = ((index ?? -1) + 1).clamp(0, _queue.length);
      _queue.insert(insertAt, LocalQueueEntry(track));
      await player.insertAudioSource(insertAt, LocalQueueEntry(track).source);
    });
  }

  Future<void> addToQueue(LocalTrack track) async {
    if (_queue.isEmpty) {
      await playTracks([track], 0);
      return;
    }
    await _command(() async {
      if (!await File(track.path).exists()) {
        error = 'This file is missing. Import it again to restore playback.';
        return;
      }
      _queue.add(LocalQueueEntry(track));
      await player.addAudioSource(LocalQueueEntry(track).source);
    });
  }

  RemoteQueueEntry? _remoteEntry(CatalogItem item, ResolvedPlayback resolved) {
    if (resolved.uri == null) return null;
    return RemoteQueueEntry(item, resolved);
  }

  /// Starts playing [item] right away, replacing the queue with it. Local
  /// resolutions (already-downloaded tracks) replay the imported file.
  Future<void> playCatalogItem(
    CatalogItem item,
    ResolvedPlayback resolved, {
    Duration position = Duration.zero,
    bool autoplay = true,
  }) async {
    if (resolved.localTrack case final local?) {
      await playTracks([local], 0, position: position, autoplay: autoplay);
      return;
    }
    final entry = _remoteEntry(item, resolved);
    if (entry == null) {
      error =
          resolved.unavailableReason ??
          'This track cannot be played on this device.';
      notifyListeners();
      return;
    }
    await playQueue([entry], 0, position: position, autoplay: autoplay);
  }

  /// Inserts a resolved online track after the current one. With nothing
  /// playing it simply starts the track.
  Future<void> playNextCatalogItem(
    CatalogItem item,
    ResolvedPlayback resolved,
  ) async {
    if (resolved.localTrack case final local?) {
      await playNext(local);
      return;
    }
    final entry = _remoteEntry(item, resolved);
    if (entry == null) {
      error =
          resolved.unavailableReason ??
          'This track cannot be played on this device.';
      notifyListeners();
      return;
    }
    if (_queue.isEmpty) {
      await playCatalogItem(item, resolved);
      return;
    }
    await _command(() async {
      final insertAt = ((index ?? -1) + 1).clamp(0, _queue.length);
      _queue.insert(insertAt, entry);
      await player.insertAudioSource(insertAt, entry.source);
    });
  }

  /// Appends a resolved online track to the queue. With nothing playing it
  /// simply starts the track.
  Future<void> addToQueueCatalogItem(
    CatalogItem item,
    ResolvedPlayback resolved,
  ) async {
    if (resolved.localTrack case final local?) {
      await addToQueue(local);
      return;
    }
    final entry = _remoteEntry(item, resolved);
    if (entry == null) {
      error =
          resolved.unavailableReason ??
          'This track cannot be played on this device.';
      notifyListeners();
      return;
    }
    if (_queue.isEmpty) {
      await playCatalogItem(item, resolved);
      return;
    }
    await _command(() async {
      _queue.add(entry);
      await player.addAudioSource(entry.source);
    });
  }

  /// Removes the queue entry at [position]. Backs the queue sheet's
  /// swipe-to-remove gesture.
  Future<void> removeFromQueue(int position) => _command(() async {
    if (position < 0 || position >= _queue.length) return;
    if (_queue.length == 1) {
      _activePlaylistId = null;
      _queue = [];
      _pending = null;
      await player.stop();
      await player.clearAudioSources();
      return;
    }
    await player.removeAudioSourceAt(position);
    _queue.removeAt(position);
  });

  Future<void> toggle() => _command(() async {
    if (!hasTrack) return;
    if (playing) {
      await player.pause();
      _writePosition();
    } else {
      if (player.processingState == ProcessingState.completed) {
        await player.seek(Duration.zero);
      }
      _play();
    }
  });

  Future<void> select(int item) => _command(() async {
    if (item < 0 || item >= _queue.length) return;
    await player.seek(Duration.zero, index: item);
    _play();
  });

  Future<void> seek(Duration position) => _command(() async {
    if (!hasTrack) return;
    _restoring = false;
    await player.seek(position);
    _writePosition();
  });

  Future<void> previous() => _command(() async {
    if (!hasTrack) return;
    if (player.hasPrevious && player.position < const Duration(seconds: 3)) {
      await player.seekToPrevious();
    } else {
      await player.seek(Duration.zero);
    }
  });

  Future<void> next() => _command(() async {
    if (player.hasNext) await player.seekToNext();
  });

  Future<void> shuffle() => _command(() async {
    if (!hasTrack) return;
    final enabled = !player.shuffleModeEnabled;
    if (enabled) await player.shuffle();
    await player.setShuffleModeEnabled(enabled);
  });

  Future<void> repeat() => _command(() async {
    final mode = switch (player.loopMode) {
      LoopMode.off => LoopMode.all,
      LoopMode.all => LoopMode.one,
      LoopMode.one => LoopMode.off,
    };
    await player.setLoopMode(mode);
  });

  Future<void> move(int oldIndex, int newIndex) => _command(() async {
    if (oldIndex == newIndex) return;
    await player.moveAudioSource(oldIndex, newIndex);
    _queue.insert(newIndex, _queue.removeAt(oldIndex));
  });

  Future<void> speed(double value) => _command(() => player.setSpeed(value));
  Future<void> volume(double value) => _command(() => player.setVolume(value));

  Future<void> _command(Future<void> Function() action) async {
    if (_busy || _disposed || _switchingProfile) return;
    if (_radioLoading && _loadingPlaylistId == null) _playlistRequest++;
    _commandDone = Completer<void>();
    _busy = true;
    error = null;
    notifyListeners();
    try {
      await action();
    } on Exception {
      _fail();
    } finally {
      _busy = false;
      _commandDone?.complete();
      _commandDone = null;
      if (!_disposed) notifyListeners();
    }
  }

  void _play() {
    _restoring = false;
    unawaited(player.play().catchError((Object _) => _fail()));
  }

  void _fail() {
    if (_disposed) return;
    error = 'The audio engine could not play this file. Check its format and try again.';
    notifyListeners();
  }

  List<CatalogItem> get guestRecent {
    final rows =
        jsonDecode(library.setting('guest-recent-saavn') ?? '[]') as List;
    return [
      for (final row in rows.whereType<Map>())
        CatalogItem(
          source: ProviderSource.jiosaavn,
          externalId: row['id'],
          title: row['title'],
          artist: row['artist'],
          album: row['album'],
          artworkUrl: row['cover'],
          streamable: true,
        ),
    ];
  }

  void _rememberGuestSong(CatalogItem song) {
    if (song.source != ProviderSource.jiosaavn ||
        !RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(song.externalId)) {
      return;
    }
    final recent = guestRecent;
    if (recent.firstOrNull?.key == song.key) return;
    recent.removeWhere((entry) => entry.key == song.key);
    recent.insert(0, song);
    library.saveSetting(
      'guest-recent-saavn',
      jsonEncode([
        for (final item in recent.take(30))
          {
            'id': item.externalId,
            'title': item.title,
            'artist': item.artist,
            'album': item.album,
            'cover': item.artworkUrl,
          },
      ]),
    );
  }

  void _writePosition() {
    if (_disposed || _switchingProfile || _restoring) return;
    final entry = _currentEntry;
    if (entry == null) return;
    final position = player.processingState == ProcessingState.completed
        ? Duration.zero
        : player.position;
    final save = onCheckpoint;
    switch (entry) {
      case LocalQueueEntry(:final track):
        if (save == null) {
          library.savePosition(track.id, position);
          return;
        }
        save(TrackMetadata.fromLocal(track), position);
      case RemoteQueueEntry(:final item):
        if (save == null) {
          _rememberGuestSong(item);
          return;
        }
        final marker = (item.historyKey, position.inMilliseconds);
        if (marker == _lastCheckpoint) return;
        _lastCheckpoint = marker;
        if (!RegExp(r'^[A-Za-z0-9_.-]{1,256}$').hasMatch(item.externalId)) {
          return;
        }
        save(
          TrackMetadata(
            key: item.historyKey,
            title: item.title.trim().isEmpty
                ? 'Untitled track'
                : String.fromCharCodes(item.title.runes.take(512)),
            artist: String.fromCharCodes(item.artist.runes.take(512)),
            album: String.fromCharCodes(item.album.runes.take(512)),
            durationMs: duration?.inMilliseconds,
          ),
          position,
        );
    }
  }

  @override
  void dispose() {
    _writePosition();
    _disposed = true;
    _checkpoint.cancel();
    _sleepTimer?.cancel();
    _sleepTick?.cancel();
    for (final stream in _subscriptions) {
      unawaited(stream.cancel());
    }
    unawaited(player.dispose());

    super.dispose();
  }
}
