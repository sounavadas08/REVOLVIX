import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../features/library/local_library.dart';
import '../features/providers/provider_contracts.dart';
import '../features/providers/spotify_import.dart' as spotify;

const spotifyClientId = String.fromEnvironment('SPOTIFY_CLIENT_ID');

const spotifyImportEnabled =
    spotifyClientId != '' || bool.fromEnvironment('SPOTIFY_PERSONAL');

class PlaylistImports extends StatefulWidget {
  const PlaylistImports({
    super.key,
    required this.library,
    required this.owner,
    required this.search,
    required this.onOpen,
  });
  final LocalLibrary library;
  final String? owner;
  final Future<SearchResults> Function(String) search;
  final void Function(String, String, List<CatalogItem>) onOpen;
  @override
  State<PlaylistImports> createState() => _PlaylistImportsState();
}

class _PlaylistImportsState extends State<PlaylistImports>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  String get keyName => 'saavn-imports.${widget.owner ?? 'guest'}';
  late final saved = jsonDecode(
    widget.library.setting(keyName) ?? '{}',
  ) as Map<String, dynamic>;
  void save() => widget.library.saveSetting(keyName, jsonEncode(saved));
  void open(String id) {
    final data = saved[id];
    widget.onOpen(id, data['name'], [
      for (final row in data['songs'])
        CatalogItem(
          source: ProviderSource.jiosaavn,
          externalId: row['id'],
          title: row['title'],
          artist: row['artist'],
          album: row['album'],
          artworkUrl: row['cover'],
          duration: row['ms'] == null
              ? null
              : Duration(milliseconds: row['ms']),
          streamable: true,
          downloadable: row['download'] == true,
        ),
    ]);
  }

  late String clientId = spotifyClientId.isEmpty
      ? widget.library.setting('spotify-public-id') ?? ''
      : spotifyClientId;
  late var session = spotify.SpotifyImport(clientId);

  Future<void> login() async {
    if (spotifyClientId.isEmpty) {
      var value = clientId;
      final id = await showDialog<String>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Personal Spotify app'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Register this redirect URI in your Spotify app settings.',
                ),
                const SelectableText('http://127.0.0.1:8000/callback'),
                TextButton(
                  onPressed: () => launchUrl(
                    Uri.https('developer.spotify.com', '/dashboard'),
                    mode: LaunchMode.externalApplication,
                  ),
                  child: const Text('Spotify Developer Dashboard'),
                ),
                TextFormField(
                  initialValue: value,
                  onChanged: (s) => value = s.trim(),
                  decoration: const InputDecoration(
                    labelText: 'Public Client ID',
                    helperText: 'Never enter a secret or password.',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, value),
              child: const Text('Continue'),
            ),
          ],
        ),
      );
      if (!mounted || id == null) return;
      if (!RegExp(r'^[a-zA-Z0-9]{32}$').hasMatch(id)) {
        setState(() => error = 'Enter the 32-character Spotify Client ID.');
        return;
      }
      clientId = id;
      widget.library.saveSetting('spotify-public-id', id);
    }
    session.close();
    session = spotify.SpotifyImport(clientId);
    await run('Finish sign-in in your browser', () async {
      lists = await session.login();
    });
  }

  List<spotify.SpotifyList>? lists;
  String? status, error;

  Future<void> run(String message, Future<void> Function() task) async {
    setState(() {
      status = message;
      error = null;
    });
    try {
      await task();
    } catch (e) {
      error = e is spotify.ImportFailure ? e.message : 'Could not complete the import. Check your connection and try again.';
    } finally {
      if (mounted) setState(() => status = null);
    }
  }

  Future<void> transfer(spotify.SpotifyList list) async {
    final result = await session.transfer(list.id, widget.search, (n) {
      if (mounted) setState(() => status = 'Checked $n tracks');
    });
    if (!mounted) return;
    if (result.songs.isEmpty) {
      error = 'No matching songs found on JioSaavn.';
      return;
    }
    final id = 'import:${list.id}';
    saved[id] = {
      'name': list.name,
      'skipped': result.skipped,
      'songs': [
        for (final s in result.songs)
          {
            'id': s.externalId,
            'title': s.title,
            'artist': s.artist,
            'album': s.album,
            'cover': s.artworkUrl,
            'ms': s.duration?.inMilliseconds,
            'download': s.downloadable,
          },
      ],
    };
    save();
    open(id);
  }

  @override
  void dispose() {
    session.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      children: [
        for (final entry in saved.entries)
          ListTile(
            leading: const Icon(Icons.queue_music),
            title: Text(entry.value['name']),
            subtitle: Text(
              'JioSaavn · ${entry.value['songs'].length} songs · ${entry.value['skipped']} skipped',
            ),
            onTap: () => open(entry.key),
            trailing: IconButton(
              tooltip: 'Remove imported playlist',
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: () => setState(() {
                saved.remove(entry.key);
                save();
              }),
            ),
          ),
        if (status != null)
          ListTile(
            leading: const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(),
            ),
            title: Text(status!),
          )
        else if (lists == null)
          ListTile(
            leading: const Icon(Icons.playlist_add),
            title: const Text(
              spotifyClientId == ''
                  ? 'Log in to Spotify'
                  : 'Continue with Spotify',
            ),
            subtitle: const Text(
              'Find your playlists and import matching JioSaavn songs.',
            ),
            onTap: login,
          )
        else ...[
          ListTile(
            title: const Text('Spotify playlists'),
            subtitle: const Text(
              'Import sends track titles and artists to JioSaavn to find matches. Only playlists you own can be imported.',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Refresh playlists',
                  onPressed: () => run('Refreshing playlists', () async {
                    lists = await session.playlists();
                  }),
                  icon: const Icon(Icons.refresh),
                ),
                IconButton(
                  tooltip: 'Disconnect Spotify',
                  onPressed: () {
                    session.close();
                    setState(() {
                      session = spotify.SpotifyImport(clientId);
                      lists = null;
                      error = null;
                    });
                  },
                  icon: const Icon(Icons.logout),
                ),
              ],
            ),
          ),
          if (lists!.isEmpty) const Text('No Spotify playlists found.'),
          for (final p in lists!)
            ListTile(
              title: Text(p.name),
              leading: IconButton(
                tooltip: 'Open on Spotify',
                icon: const Icon(Icons.open_in_new),
                onPressed: () => launchUrl(
                  Uri.https('open.spotify.com', '/playlist/${p.id}'),
                  mode: LaunchMode.externalApplication,
                ),
              ),
              trailing: p.owned
                  ? TextButton(
                      onPressed: () =>
                          run('Fetching tracks', () => transfer(p)),
                      child: const Text('Import'),
                    )
                  : const Text('Following'),
            ),
        ],
        if (error != null) ListTile(title: Text(error!)),
      ],
    );
  }
}
