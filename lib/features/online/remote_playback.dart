import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../playback/playback_controller.dart';
import 'cloud_account.dart';
import 'library_sync.dart';
import 'sync_models.dart';

typedef PlayerRequest = Future<Map<String, Object?>> Function(
  String,
  Map<String, Object?>,
);

/// A new random identifier on every track change invalidates delayed commands.
class PlaybackPublisher {
  PlaybackPublisher(this.player, this.request) {
    player.addListener(_changed);
    _changed();
  }
  final PlaybackController player;
  final PlayerRequest request;
  Timer? _timer;
  bool _closed = false, _sending = false;
  String _instance = newSyncId();
  Object? _track;
  bool? _playing;
  void _changed() {
    final track = player.current ?? player.remoteCurrent;
    if (!identical(track, _track)) {
      _track = track;
      _instance = newSyncId();
      _playing = null;
    }
    if (track == null || player.busy || _closed) return;
    if (_playing != player.playing) {
      _playing = player.playing;
      _timer?.cancel();
      _timer = Timer(Duration.zero, _publish);
    }
  }

  Future<void> _publish() async {
    if (_sending || _closed || !player.hasTrack) return;
    _sending = true;
    final instance = _instance;
    var delay = const Duration(seconds: 3);
    try {
      final result = await request('publish', {
        'instance': instance,
        'title': player.activeTitle ?? '',
        'artist': player.activeArtist ?? '',
        'playing': player.playing,
        'next': player.hasNext,
      });
      if (_closed || player.busy || instance != _instance || !player.hasTrack) {
        return;
      }
      switch (result['command']) {
        case 'play':
          if (!player.playing) await player.toggle();
        case 'pause':
          if (player.playing) await player.toggle();
        case 'next':
          if (player.hasNext) await player.next();
        case 'previous':
          await player.previous();
      }
      if (result['command'] != null) delay = Duration.zero;
    } on Exception {
      delay = const Duration(seconds: 10);
    } finally {
      _sending = false;
      if (!_closed && player.hasTrack) {
        _timer?.cancel();
        _timer = Timer(instance == _instance ? delay : Duration.zero, _publish);
      }
    }
  }

  void dispose() {
    _closed = true;
    _timer?.cancel();
    player.removeListener(_changed);
  }
}

class DeviceControls extends StatefulWidget {
  const DeviceControls({super.key, required this.account});
  final CloudAccount account;
  @override
  State<DeviceControls> createState() => _DeviceControlsState();
}

class _DeviceControlsState extends State<DeviceControls> {
  late final String? owner = widget.account.sync.owner;
  Timer? timer;
  List<Map>? devices;
  bool busy = false;
  String? message;
  @override
  void initState() {
    super.initState();
    widget.account.sync.addListener(_session);
    unawaited(_refresh());
  }

  void _session() {
    if (owner != widget.account.sync.owner ||
        widget.account.sync.status == SyncStatus.revoked) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }
    }
  }

  Future<void> _refresh([Map? target, String? action]) async {
    if (busy || owner != widget.account.sync.owner) return;
    timer?.cancel();
    busy = true;
    if (target != null) setState(() {});
    try {
      String? notice;
      if (target != null) {
        final response = await widget.account.playerRequest('send', {
          'target': target['id'],
          'instance': target['instance'],
          'command': action,
        });
        if (response['accepted'] != true) {
          notice = 'Device changed or busy. Try again.';
        }
      }
      if (!mounted || owner != widget.account.sync.owner) return;
      final result = await widget.account.playerRequest('list', {});
      if (!mounted) return;
      devices = (result['devices'] as List).cast<Map>();
      message = notice;
    } on Exception {
      message = 'Cannot reach devices. Check your connection.';
      devices = [];
    } finally {
      if (mounted) {
        setState(() => busy = false);
        timer = Timer(const Duration(seconds: 2), _refresh);
      }
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    widget.account.sync.removeListener(_session);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.all(18),
      children: [
        Text(
          'Control another device',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        if (message != null)
          Text(message!)
        else if (devices == null)
          const LinearProgressIndicator()
        else if (devices!.isEmpty)
          const Text(
            'Play a song in REVOLVIX on another phone or computer signed in to this account.',
          ),
        for (final device in devices ?? <Map>[])
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: Icon(
                    device['platform'] == 'android'
                        ? Icons.phone_android
                        : Icons.computer,
                  ),
                  title: Text(
                    '${device['label']} · ${device['id'].toString().substring(0, 4)}',
                  ),
                  subtitle: Text('${device['title']} · ${device['artist']}'),
                ),
                if (device['pending'] == true)
                  const LinearProgressIndicator()
                else
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        tooltip: 'Previous or restart',
                        onPressed: busy
                            ? null
                            : () => _refresh(device, 'previous'),
                        icon: const Icon(Icons.skip_previous),
                      ),
                      IconButton.filled(
                        tooltip: device['playing'] ? 'Pause' : 'Play',
                        onPressed: busy
                            ? null
                            : () => _refresh(
                                device,
                                device['playing'] ? 'pause' : 'play',
                              ),
                        icon: Icon(
                          device['playing'] ? Icons.pause : Icons.play_arrow,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Next',
                        onPressed: busy || device['next'] != true
                            ? null
                            : () => _refresh(device, 'next'),
                        icon: const Icon(Icons.skip_next),
                      ),
                    ],
                  ),
              ],
            ),
          ),
      ],
    ),
  );
}
