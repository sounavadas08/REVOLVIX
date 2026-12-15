import 'package:material_ui/material_ui.dart';

import '../../design_system/liquid_glass.dart';
import '../playback/playback_controller.dart';
import 'local_library.dart';
import 'playlist_sheets.dart';
import 'top_filter_chips.dart';

enum LibraryTab { songs, albums, artists, playlists }

typedef TrackRowBuilder = Widget Function(List<LocalTrack> tracks, int index);

class LibraryBrowserView extends StatefulWidget {
  const LibraryBrowserView({
    super.key,
    required this.library,
    required this.playback,
    required this.tracks,
    required this.effects,
    required this.buildTrackRow,
    required this.onImport,
    required this.onImportFolder,
    required this.importing,
    required this.onLibraryChanged,
    required this.onNotice,
    this.initialTab = LibraryTab.songs,
  });

  final LocalLibrary library;
  final PlaybackController playback;
  final List<LocalTrack> tracks;
  final bool effects;
  final TrackRowBuilder buildTrackRow;
  final VoidCallback onImport;
  final VoidCallback onImportFolder;
  final bool importing;
  final VoidCallback onLibraryChanged;
  final void Function(String message) onNotice;
  final LibraryTab initialTab;

  @override
  State<LibraryBrowserView> createState() => _LibraryBrowserViewState();
}

class _LibraryBrowserViewState extends State<LibraryBrowserView> {
  late LibraryTab _tab = widget.initialTab;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TopFilterChips(
                options: LibraryTab.values.map((t) => t.name).toList(),
                selected: _tab.name,
                onSelected: (name) =>
                    setState(() => _tab = LibraryTab.values.byName(name)),
              ),
            ),
            if (_tab == LibraryTab.playlists)
              IconButton(
                tooltip: 'New playlist',
                onPressed: () async {
                  final created = await showCreatePlaylistDialog(
                    context,
                    widget.library,
                  );
                  if (created != null && mounted) {
                    setState(() {});
                    widget.onLibraryChanged();
                  }
                },
                icon: Icon(
                  Icons.playlist_add_rounded,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: switch (_tab) {
            LibraryTab.songs => _songsView(),
            LibraryTab.albums => _albumsView(),
            LibraryTab.artists => _artistsView(),
            LibraryTab.playlists => _playlistsView(),
          },
        ),
      ],
    );
  }

  Widget _songsView() {
    final tracks = widget.tracks;
    if (tracks.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 110),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const RevolvixMark(size: 56),
              const SizedBox(height: 14),
              Text(
                'Import audio to start your library.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: widget.importing ? null : widget.onImport,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Import audio'),
                  ),
                  OutlinedButton.icon(
                    onPressed: widget.importing ? null : widget.onImportFolder,
                    icon: const Icon(Icons.create_new_folder_outlined),
                    label: const Text('Import folder'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 104),
      itemCount: tracks.length,
      itemBuilder: (context, index) => widget.buildTrackRow(tracks, index),
    );
  }

  Widget _albumsView() {
    final albums = widget.library.albums();
    if (albums.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(24, 24, 24, 110),
          child: Text(
            'Albums from imported track metadata appear here.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.only(bottom: 104),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 200,
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
        childAspectRatio: 0.76,
      ),
      itemCount: albums.length,
      itemBuilder: (context, i) {
        final album = albums[i];
        return InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _openTrackCollectionSheet(
            title: album.name,
            subtitle:
                '${album.artist} · ${album.tracks.length} ${album.tracks.length == 1 ? 'track' : 'tracks'}',
            coverPath: album.coverPath,
            tracks: album.tracks,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => TrackArtwork(
                    size: box.maxWidth,
                    path: album.coverPath,
                    radius: 16,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                album.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
              Text(
                album.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _artistsView() {
    final artists = widget.library.artists();
    if (artists.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(24, 24, 24, 110),
          child: Text(
            'Artists from imported track metadata appear here.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 104),
      itemCount: artists.length,
      itemBuilder: (context, i) {
        final artist = artists[i];
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 6,
            vertical: 4,
          ),
          leading: TrackArtwork(size: 48, path: artist.coverPath, radius: 24),
          title: Text(
            artist.name,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            '${artist.tracks.length} ${artist.tracks.length == 1 ? 'track' : 'tracks'}',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          trailing: Icon(
            Icons.chevron_right_rounded,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          onTap: () => _openTrackCollectionSheet(
            title: artist.name,
            subtitle:
                '${artist.tracks.length} ${artist.tracks.length == 1 ? 'track' : 'tracks'}',
            coverPath: artist.coverPath,
            tracks: artist.tracks,
          ),
        );
      },
    );
  }

  Widget _playlistsView() {
    final playlists = widget.library.playlists();
    if (playlists.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 110),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.queue_music_rounded,
                size: 40,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              const Text(
                'No playlists yet.',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
              ),
              const SizedBox(height: 6),
              Text(
                'Group your tracks into custom playlists for quick listening.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () async {
                  final created = await showCreatePlaylistDialog(
                    context,
                    widget.library,
                  );
                  if (created != null && mounted) {
                    setState(() {});
                    widget.onLibraryChanged();
                  }
                },
                icon: const Icon(Icons.add_rounded),
                label: const Text('Create playlist'),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 104),
      itemCount: playlists.length,
      itemBuilder: (context, i) {
        final pl = playlists[i];
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 6,
            vertical: 4,
          ),
          leading: TrackArtwork(size: 48, path: pl.coverPath, radius: 12),
          title: Text(
            pl.name,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            '${pl.trackCount} ${pl.trackCount == 1 ? 'track' : 'tracks'}',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          trailing: PopupMenuButton<String>(
            icon: Icon(
              Icons.more_vert_rounded,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            onSelected: (action) async {
              if (action == 'rename') {
                final controller = TextEditingController(text: pl.name);
                final updated = await showDialog<String>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Rename playlist'),
                    content: TextField(controller: controller, autofocus: true),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () =>
                            Navigator.pop(context, controller.text),
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                );
                controller.dispose();
                if (updated != null && updated.trim().isNotEmpty && mounted) {
                  widget.library.renamePlaylist(pl.id, updated);
                  setState(() {});
                }
              } else if (action == 'delete') {
                widget.library.deletePlaylist(pl.id);
                if (mounted) setState(() {});
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'rename', child: Text('Rename')),
              PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
          onTap: () {
            final plTracks = widget.library.playlistTracks(pl.id);
            _openTrackCollectionSheet(
              title: pl.name,
              subtitle:
                  '${plTracks.length} ${plTracks.length == 1 ? 'track' : 'tracks'}',
              coverPath: pl.coverPath,
              tracks: plTracks,
              playlistId: pl.id,
            );
          },
        );
      },
    );
  }

  Future<void> _openTrackCollectionSheet({
    required String title,
    required String subtitle,
    required String? coverPath,
    required List<LocalTrack> tracks,
    String? playlistId,
  }) async {
    await showGlassSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,

      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setModalState) {
          final currentTracks = playlistId != null
              ? widget.library.playlistTracks(playlistId)
              : tracks;
          return SizedBox(
            height: MediaQuery.sizeOf(context).height * .78,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
                  child: Row(
                    children: [
                      TrackArtwork(size: 64, path: coverPath, radius: 14),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              style: TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (currentTracks.isNotEmpty)
                        FilledButton.icon(
                          onPressed: () {
                            Navigator.pop(sheetContext);
                            widget.playback.playTracks(currentTracks, 0);
                          },
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const Text('Play'),
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: Color(0x1fffffff)),
                Expanded(
                  child: currentTracks.isEmpty
                      ? Center(
                          child: Text(
                            'No tracks here yet.',
                            style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
                          itemCount: currentTracks.length,
                          itemBuilder: (context, i) =>
                              widget.buildTrackRow(currentTracks, i),
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
