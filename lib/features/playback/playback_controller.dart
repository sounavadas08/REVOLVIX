import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import '../library/local_library.dart';

class PlaybackController extends ChangeNotifier {
  PlaybackController(this.library, {AudioPlayer? player})
    : player = player ?? AudioPlayer() {
    _subscriptions = [
      this.player.playerStateStream.listen((state) {
        if (state.processingState == ProcessingState.completed ||
            !state.playing) {
          _writePosition();
        }
        notifyListeners();
      }),
      this.player.currentIndexStream.listen((_) {
        if (!_busy) _writePosition();
        notifyListeners();
      }),
      this.player.durationStream.listen((_) => notifyListeners()),
      this.player.shuffleModeEnabledStream.listen((_) => notifyListeners()),
      this.player.loopModeStream.listen((_) => notifyListeners()),
      this.player.errorStream.listen((_) => _fail()),
    ];
    _checkpoint = Timer.periodic(const Duration(seconds: 5), (_) {
      if (playing) _writePosition();
    });
  }

  final LocalLibrary library;
  final AudioPlayer player;
  late final List<StreamSubscription<Object?>> _subscriptions;
  late final Timer _checkpoint;
  List<LocalTrack> _queue = [];
  bool _busy = false;
  bool _disposed = false;
  String? error;

  List<LocalTrack> get queue => List.unmodifiable(_queue);
  int? get index => player.currentIndex;
  LocalTrack? get current {
    final item = index;
    return item == null || item < 0 || item >= _queue.length
        ? null
        : _queue[item];
  }

  bool get busy => _busy;
  bool get playing =>
      player.playing && player.processingState != ProcessingState.completed;
  Duration? get duration => player.duration ?? current?.duration;

  Future<void> playTracks(
    List<LocalTrack> tracks,
    int start, {
    Duration position = Duration.zero,
  }) async {
    if (_busy || start < 0 || start >= tracks.length) return;
    await _command(() async {
      _writePosition();
      if (!await File(tracks[start].path).exists()) {
        error = 'This file is missing. Import it again to restore playback.';
        return;
      }
      await player.pause();
      _queue = List.of(tracks);
      await player.setAudioSources(
        tracks.map(_source).toList(),
        initialIndex: start,
        initialPosition: position,
      );
      _writePosition();
      _play();
    });
  }

  AudioSource _source(LocalTrack track) {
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

  Future<void> toggle() => _command(() async {
    if (current == null) return;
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
    if (current == null) return;
    await player.seek(position);
    _writePosition();
  });

  Future<void> previous() => _command(() async {
    if (current == null) return;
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
    if (current == null) return;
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
    if (_busy || _disposed) return;
    _busy = true;
    error = null;
    notifyListeners();
    try {
      await action();
    } on Exception {
      _fail();
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  void _play() => unawaited(player.play().catchError((Object _) => _fail()));

  void _fail() {
    if (_disposed) return;
    error = 'The audio engine could not play this file. Check its format and try again.';
    notifyListeners();
  }

  void _writePosition() {
    final track = current;
    if (track == null || _disposed) return;
    final complete = player.processingState == ProcessingState.completed;
    library.savePosition(track.id, complete ? Duration.zero : player.position);
  }

  @override
  void dispose() {
    _writePosition();
    _disposed = true;
    _checkpoint.cancel();
    for (final stream in _subscriptions) {
      unawaited(stream.cancel());
    }
    unawaited(player.dispose());
    super.dispose();
  }
}
