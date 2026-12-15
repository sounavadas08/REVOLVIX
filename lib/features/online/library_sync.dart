import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../library/local_library.dart';
import 'sync_cache.dart';
import 'sync_models.dart';

enum SyncStatus {
  signedOut,
  waiting,
  syncing,
  upToDate,
  offline,
  conflict,
  revoked,
  unavailable,
}

class LibrarySync extends ChangeNotifier {
  LibrarySync(this._cache, this._transport);

  final SyncCache _cache;
  final SyncTransport _transport;
  String? _owner;
  String? _deviceId;
  int _generation = 0;
  int _failureCount = 0;
  int? _dismissedResume;
  bool _registered = false;
  bool _foreground = true;
  Completer<void>? _inFlight;
  bool _rerun = false;
  bool _disposed = false;
  bool _relinking = false;
  Timer? _timer;
  Map<String, TrackMetadata> _favorites = {};
  CloudResume? _resume;
  SyncStatus status = SyncStatus.signedOut;

  String? get owner => _owner;
  List<CloudResume> _history = const [];
  List<CloudResume> get history => _history;
  String? get savedQueue => _owner == null ? null : _cache.savedQueue(_owner!);
  void saveQueue(String queue) {
    if (_owner case final owner?) _cache.saveQueue(owner, queue);
  }

  bool get active => _owner != null;
  String? get deviceId => _deviceId;
  Iterable<TrackMetadata> get favorites => _favorites.values;
  int get pending => _owner == null ? 0 : _cache.pendingCount(_owner!);
  bool isLiked(String trackKey) => _favorites.containsKey(trackKey);

  CloudResume? get resumeOffer {
    final resume = _resume;
    return resume == null ||
            resume.deviceId == _deviceId ||
            resume.revision == _dismissedResume ||
            resume.position <= Duration.zero
        ? null
        : resume;
  }

  void attach(String? owner) {
    if (_disposed || _owner == owner) return;
    _generation++;
    _timer?.cancel();
    _owner = owner;
    _deviceId = owner == null ? null : _cache.deviceFor(owner);
    _registered = false;
    _failureCount = 0;
    _dismissedResume = null;
    status = owner == null ? SyncStatus.signedOut : SyncStatus.waiting;
    _reload();
    _schedule(Duration.zero);
  }

  void setForeground(bool foreground) {
    _foreground = foreground;
    if (!foreground) {
      _timer?.cancel();
    } else {
      _schedule(Duration.zero);
    }
  }

  void setFavorite(TrackMetadata track, bool liked) =>
      _queue(SyncKind.favorite, {...track.toJson(), 'liked': liked});

  void saveResume(ResumePoint point) {
    saveCheckpoint(TrackMetadata.fromLocal(point.track), point.position);
  }

  void saveCheckpoint(TrackMetadata track, Duration position) {
    _queue(SyncKind.resume, {
      ...track.toJson(),
      'position_ms': position.inMilliseconds.clamp(0, 2147483647),
    });
  }

  void dismissResume(int revision) {
    _dismissedResume = revision;
    notifyListeners();
  }

  void _queue(SyncKind kind, Map<String, Object?> data) {
    final owner = _owner;
    if (owner == null || _disposed || status == SyncStatus.revoked) return;
    _cache.queue(owner, kind, data);
    _reload();
    _schedule(const Duration(milliseconds: 350));
  }

  Future<void> flushBeforeSignOut() async {
    final owner = _owner;
    await _inFlight?.future;
    while (owner != null && owner == _owner && pending > 0 && !_disposed) {
      final before = pending;
      await refresh();
      if (pending >= before || status == SyncStatus.offline) break;
    }
  }

  Future<void> refresh() async {
    final owner = _owner;
    final device = _deviceId;
    if (owner == null ||
        device == null ||
        _disposed ||
        status == SyncStatus.revoked) {
      return;
    }
    _timer?.cancel();
    if (_inFlight case final active?) {
      _rerun = true;
      await active.future;
      return;
    }

    _inFlight = Completer<void>();
    final generation = _generation;
    status = SyncStatus.syncing;
    notifyListeners();
    try {
      if (!_registered) {
        await _transport.register(owner, device);
        if (!_isCurrent(generation)) return;
        _registered = true;
      }
      final caughtUp = await _pull(owner, device, generation);
      if (!_isCurrent(generation)) return;
      if (!caughtUp) {
        _rerun = true;
        return;
      }
      var conflict = false;
      for (var i = 0; i < 24; i++) {
        final mutation = _cache.next(owner);
        if (mutation == null) break;
        final result = await _transport.apply(mutation, device);
        if (!_isCurrent(generation)) return;
        _cache.acknowledge(mutation, result, device);
        conflict |= !result.applied;
      }
      if (!await _pull(owner, device, generation)) _rerun = true;
      if (!_isCurrent(generation)) return;
      _failureCount = 0;
      status = conflict ? SyncStatus.conflict : SyncStatus.upToDate;
      if (_cache.pendingCount(owner) > 0) _rerun = true;
      _reload();
    } on SyncRequestException catch (error) {
      if (!_isCurrent(generation)) return;
      _failureCount++;
      status = error.deviceUnavailable
          ? SyncStatus.revoked
          : error.configurationError
          ? SyncStatus.unavailable
          : SyncStatus.offline;
      _reload();
    } on Exception {
      if (!_isCurrent(generation)) return;
      _failureCount++;
      status = SyncStatus.offline;
      _reload();
    } finally {
      _inFlight!.complete();
      _inFlight = null;
      final due = _rerun
          ? const Duration(milliseconds: 200)
          : Duration(
              seconds: _failureCount == 0
                  ? 20
                  : min(120, 4 << min(_failureCount, 5)),
            );
      _rerun = false;
      _schedule(due);
    }
  }

  Future<bool> _pull(String owner, String device, int generation) async {
    for (var i = 0; i < 6; i++) {
      final after = _cache.cursor(owner);
      final page = await _transport.pull(owner, device, after);
      if (!_isCurrent(generation)) return false;
      if (page.cursor < after ||
          (page.hasMore && page.cursor <= after) ||
          page.changes.any(
            (change) =>
                change.revision <= after || change.revision > page.cursor,
          )) {
        throw const SyncRequestException(configurationError: true);
      }
      _cache.applyPage(owner, page);
      if (!page.hasMore) return true;
    }
    return false;
  }

  Future<bool> registerAgain() async {
    final owner = _owner;
    if (owner == null || status != SyncStatus.revoked || _relinking) {
      return false;
    }
    _relinking = true;
    final generation = _generation;
    try {
      final replacement = _cache.relinkCandidate(owner);
      await _transport.register(owner, replacement);
      if (!_isCurrent(generation)) return false;
      _generation++;
      _cache.replaceDevice(owner, replacement);
      _deviceId = replacement;
      _registered = true;
      status = SyncStatus.waiting;
      _reload();
      _schedule(Duration.zero);
      return true;
    } on Exception {
      return false;
    } finally {
      _relinking = false;
    }
  }

  Future<List<CloudDevice>> devices() async {
    final owner = _owner;
    final generation = _generation;
    if (owner == null) return [];
    final result = await _transport.devices(owner);
    return _isCurrent(generation) ? result : [];
  }

  Future<void> revoke(CloudDevice other) async {
    final owner = _owner;
    final device = _deviceId;
    if (owner == null || device == null || other.id == device) return;
    await _transport.revoke(owner, device, other.id);
  }

  void _reload() {
    final owner = _owner;
    _favorites = owner == null
        ? {}
        : {for (final track in _cache.favorites(owner)) track.key: track};
    _history = owner == null
        ? const []
        : List.unmodifiable(_cache.history(owner));
    _resume = owner == null ? null : _cache.resume(owner);
    notifyListeners();
  }

  bool _isCurrent(int generation) => !_disposed && generation == _generation;

  void _schedule(Duration delay) {
    if (_disposed ||
        !_foreground ||
        _owner == null ||
        status == SyncStatus.revoked) {
      return;
    }
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(refresh()));
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
